// VGRAM full-screen player, queue and time-aligned lyrics.
import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import UniversalMediaPlayer
import Display
import PhotoResources
import MediaPlayer
import AVKit
import AVFoundation
import CoreMedia
import SGSimpleSettings
import TelegramUIPreferences
import PeerMessagesMediaPlaylist
import UndoUI

struct VGLyricsWord: Codable {
    let text: String
    let time: Double?
    // MARK: VGRAM — when the word stops being sung (heard in the song): a held word keeps its fill until then
    var end: Double? = nil
}

// MARK: VGRAM — item 319: backing vocals are the parts of a line in brackets, «(Кто?)»; they go under the line in a
// small font, like Apple Music, and the big line fills without them.
func vgSplitBackingVocals(_ text: String) -> (main: String, backing: String?) {
    guard text.contains("("), text.contains(")") else {
        return (text, nil)
    }
    var main = ""
    var backing: [String] = []
    var current = ""
    var depth = 0
    for character in text {
        if character == "(" {
            depth += 1
            if depth == 1 {
                current = ""
                continue
            }
        } else if character == ")" && depth > 0 {
            depth -= 1
            if depth == 0 {
                let part = current.trimmingCharacters(in: .whitespaces)
                if !part.isEmpty {
                    backing.append(part)
                }
                continue
            }
        }
        if depth > 0 {
            current.append(character)
        } else {
            main.append(character)
        }
    }
    let cleanMain = main.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    if cleanMain.isEmpty || backing.isEmpty {
        return (text, nil)
    }
    return (cleanMain, backing.joined(separator: " · "))
}

struct VGLyricsLine: Codable {
    let time: Double?
    let text: String
    // MARK: VGRAM — word timings from enhanced LRC (<mm:ss.xx> before a word), when the lyrics have them
    let words: [VGLyricsWord]
}

private func vgParseTimestamp(_ tag: Substring) -> Double? {
    let parts = tag.split(separator: ":")
    if parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]),
       minutes.isFinite, seconds.isFinite, minutes >= 0, minutes < 10000, seconds >= 0, seconds < 60 {
        return minutes * 60.0 + seconds
    }
    return nil
}

private func vgParseWords(_ text: String) -> (plain: String, words: [VGLyricsWord]) {
    var words: [VGLyricsWord] = []
    var plain = ""
    var rest = Substring(text)
    var pendingTime: Double?
    while !rest.isEmpty {
        if rest.hasPrefix("<"), let close = rest.firstIndex(of: ">"), let time = vgParseTimestamp(rest[rest.index(after: rest.startIndex) ..< close]) {
            if let last = words.last, let start = last.time, time > start {
                words[words.count - 1].end = time
            }
            pendingTime = time
            rest = rest[rest.index(after: close)...]
            continue
        }
        var chunkEnd = rest.endIndex
        if let next = rest.dropFirst().firstIndex(of: "<") {
            chunkEnd = next
        }
        let chunk = String(rest[..<chunkEnd])
        rest = rest[chunkEnd...]
        plain += chunk
        for piece in chunk.split(separator: " ", omittingEmptySubsequences: true) {
            words.append(VGLyricsWord(text: String(piece), time: pendingTime))
            pendingTime = nil
        }
    }
    return (plain.trimmingCharacters(in: .whitespaces), words)
}

private func vgParseLyrics(synced: String?, plain: String?) -> [VGLyricsLine] {
    if let synced, !synced.isEmpty {
        var lines: [VGLyricsLine] = []
        let rows = synced.components(separatedBy: .newlines)
        // LRC positive offsets advance the display, including enhanced word stamps.
        var advance = 0.0
        for row in rows where row.lowercased().hasPrefix("[offset:") {
            if let close = row.firstIndex(of: "]"),
               let ms = Double(row[..<close].dropFirst(8).trimmingCharacters(in: .whitespaces)), ms.isFinite {
                advance = ms / 1000.0
            }
        }
        for raw in rows {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                if let time = vgParseTimestamp(rest[rest.index(after: rest.startIndex) ..< close]) {
                    times.append(time)
                }
                rest = rest[rest.index(after: close)...]
            }
            let parsed = vgParseWords(String(rest).trimmingCharacters(in: .whitespaces))
            for time in times {
                let empty = parsed.plain.isEmpty
                let start = time - advance
                let shift = time - (times.first ?? time) - advance
                let words = parsed.words.map { word in
                    VGLyricsWord(text: word.text, time: word.time.map { $0 + shift }, end: word.end.map { $0 + shift })
                }
                lines.append(VGLyricsLine(time: start, text: empty ? "♪" : parsed.plain, words: empty ? [VGLyricsWord(text: "♪", time: start)] : words))
            }
        }
        lines.sort(by: { ($0.time ?? 0.0) < ($1.time ?? 0.0) })
        if !lines.isEmpty {
            return lines
        }
    }
    if let plain, !plain.isEmpty {
        return plain.components(separatedBy: .newlines).map { text in
            return VGLyricsLine(time: nil, text: text, words: text.split(separator: " ").map { VGLyricsWord(text: String($0), time: nil) })
        }
    }
    return []
}

/// The title without what lyrics libraries don't have: "(Official Video)", "[prod. …]", "feat. …", quotes.
private func vgCleanSongTitle(_ text: String) -> String {
    var result = text
    for (open, close) in [("(", ")"), ("[", "]"), ("{", "}")] {
        while let start = result.range(of: open), let end = result.range(of: close, range: start.upperBound ..< result.endIndex) {
            result.removeSubrange(start.lowerBound ..< end.upperBound)
        }
    }
    for marker in [" feat.", " ft.", " feat ", " ft ", " при уч.", " | "] {
        if let range = result.range(of: marker, options: .caseInsensitive) {
            result = String(result[..<range.lowerBound])
        }
    }
    result = result.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
    return result.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—_.")))
}

// MARK: VGRAM — more tries before the words are recognised (item 193): the exact title, then a cleaned one, then
// "Artist - Title" written in the title itself (common for files sent in chats)
/// MARK: VGRAM — item 270 (as in AyuGram build-223501): a sped-up, slowed or nightcore version takes the lyrics of the
/// original, re-timed to its tempo (the ratio of the two lengths).
private var vgLyricsTempoVariant = false

private func vgIsTempoVariant(_ title: String) -> Bool {
    let lower = title.lowercased()
    for tag in ["sped up", "speed up", "spedup", "slowed", "nightcore", "daycore", "ускорен", "замедлен", "speed version"] where lower.contains(tag) {
        return true
    }
    return false
}

/// MARK: VGRAM — item 274: lyrics in another writing system than the song's name (a Chinese text for «Роман — Винтаж») are
/// of another song and are passed over.
private func vgScriptKind(_ text: String) -> (cjk: Int, letters: Int) {
    var cjk = 0
    var letters = 0
    for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
        letters += 1
        switch scalar.value {
        case 0x3040 ... 0x30FF, 0x3400 ... 0x4DBF, 0x4E00 ... 0x9FFF, 0xAC00 ... 0xD7AF, 0xF900 ... 0xFAFF:
            cjk += 1
        default:
            break
        }
    }
    return (cjk, letters)
}

private func vgLyricsFitScript(_ lines: [VGLyricsLine], title: String, artist: String) -> [VGLyricsLine] {
    let name = vgScriptKind(title + " " + artist)
    if name.letters == 0 || name.cjk > 0 {
        return lines
    }
    let body = vgScriptKind(lines.prefix(40).map { $0.text }.joined(separator: " "))
    if body.letters > 20 && Double(body.cjk) / Double(body.letters) > 0.3 {
        return []
    }
    return lines
}

func vgFetchLyrics(title: String, artist: String, duration: Double, completion originalCompletion: @escaping ([VGLyricsLine]) -> Void) {
    vgLyricsTempoVariant = vgIsTempoVariant(title)
    var wordQueries: [String] = []
    var wordArtist = artist
    let completion: ([VGLyricsLine]) -> Void = { lines in
        let fitted = vgLyricsFitScript(lines, title: title, artist: artist)
        vgAddWordTimes(fitted, queries: wordQueries, expectedArtist: wordArtist, duration: duration, completion: { withWords in
            originalCompletion(withWords)
        })
    }
    var attempts: [(String, String)] = [(title, artist)]
    func add(_ t: String, _ a: String) {
        let t = t.trimmingCharacters(in: .whitespaces)
        let a = a.trimmingCharacters(in: .whitespaces)
        if !t.isEmpty && !attempts.contains(where: { $0.0.lowercased() == t.lowercased() && $0.1.lowercased() == a.lowercased() }) {
            attempts.append((t, a))
        }
    }
    var cleanTitle = vgCleanSongTitle(title)
    var cleanArtist = vgCleanSongTitle(artist)
    add(cleanTitle, cleanArtist)
    for separator in [" - ", " – ", " — "] {
        if let range = title.range(of: separator) {
            let left = vgCleanSongTitle(String(title[..<range.lowerBound]))
            let right = vgCleanSongTitle(String(title[range.upperBound...]))
            add(right, left)
            if !cleanArtist.isEmpty {
                add(right, cleanArtist)
            }
            if cleanArtist.isEmpty {
                cleanTitle = right
                cleanArtist = left
            }
            break
        }
    }
    // MARK: VGRAM — item 263: the title and the performer are also tried in the other alphabet (Vintage — Винтаж,
    // «Знак Водолея» — Znak Vodoleya), in every pairing, and the title on its own; the found song is then told apart by
    // its length, so a performer written in another language no longer hides the lyrics
    let titleVariants = vgUnique([cleanTitle, vgToLatin(cleanTitle), vgToCyrillic(cleanTitle)])
    let artistVariants = vgUnique([cleanArtist, vgToLatin(cleanArtist), vgToCyrillic(cleanArtist)])
    for t in titleVariants {
        for a in artistVariants {
            add(t, a)
        }
    }
    // MARK: VGRAM — item 270: only the first performer of several («A, B & C» → «A»)
    var firstArtist = cleanArtist
    for separator in [",", " & ", ";", " feat", " ft.", " x ", " и ", " and ", "/", " + "] {
        if let range = firstArtist.range(of: separator, options: .caseInsensitive) {
            firstArtist = String(firstArtist[..<range.lowerBound])
        }
    }
    firstArtist = firstArtist.trimmingCharacters(in: .whitespaces)
    if !firstArtist.isEmpty, firstArtist.lowercased() != cleanArtist.lowercased() {
        for t in titleVariants {
            add(t, firstArtist)
        }
    }
    for t in titleVariants {
        add(t, "")
    }
    // MARK: VGRAM — more places to look (item 211): LRCLIB first (every spelling), then its free-text search, then
    // NetEase Cloud Music (lines with times), then lyrics.ovh (words only). Lyrics with times win over plain ones.
    var plainFallback: [VGLyricsLine] = []
    var queries: [String] = []
    for t in titleVariants {
        for a in artistVariants + [""] {
            let query = (a + " " + t).trimmingCharacters(in: .whitespaces)
            if !query.isEmpty && !queries.contains(where: { $0.lowercased() == query.lowercased() }) {
                queries.append(query)
            }
        }
    }
    wordQueries = queries
    wordArtist = cleanArtist
    func finish() {
        if !plainFallback.isEmpty {
            completion(plainFallback)
            return
        }
        var pairs: [(String, String)] = []
        for t in titleVariants {
            for a in artistVariants where !a.isEmpty {
                pairs.append((t, a))
            }
        }
        func ovh(_ index: Int) {
            guard index < pairs.count, index < 6 else {
                completion([])
                return
            }
            vgFetchLyricsOvh(title: pairs[index].0, artist: pairs[index].1, completion: { found in
                let lines = vgLyricsFitScript(found, title: title, artist: artist)
                if !lines.isEmpty {
                    completion(lines)
                } else {
                    ovh(index + 1)
                }
            })
        }
        ovh(0)
    }
    func netEase(_ index: Int) {
        guard index < queries.count, index < 6 else {
            finish()
            return
        }
        vgFetchNetEaseLyrics(query: queries[index], expectedArtist: cleanArtist, duration: duration, completion: { found in
            let lines = vgLyricsFitScript(found, title: title, artist: artist)
            if !lines.isEmpty {
                completion(lines)
                return
            }
            netEase(index + 1)
        })
    }
    func freeText(_ index: Int) {
        guard index < queries.count, index < 6 else {
            netEase(0)
            return
        }
        vgFetchLyricsQuery(queries[index], expectedArtist: cleanArtist, duration: duration, completion: { found in
            let lines = vgLyricsFitScript(found, title: title, artist: artist)
            if lines.first?.time != nil {
                completion(lines)
                return
            }
            if plainFallback.isEmpty && !lines.isEmpty {
                plainFallback = lines
            }
            freeText(index + 1)
        })
    }
    func next(_ index: Int) {
        guard index < attempts.count, index < 14 else {
            freeText(0)
            return
        }
        let expected = attempts[index].1.isEmpty ? cleanArtist : attempts[index].1
        vgFetchLyricsOnce(title: attempts[index].0, artist: attempts[index].1, expectedArtist: expected, duration: duration, completion: { found in
            let lines = vgLyricsFitScript(found, title: title, artist: artist)
            if lines.first?.time != nil {
                completion(lines)
            } else {
                if plainFallback.isEmpty && !lines.isEmpty {
                    plainFallback = lines
                }
                next(index + 1)
            }
        })
    }
    next(0)
}

private func vgUnique(_ values: [String]) -> [String] {
    var result: [String] = []
    for value in values {
        let value = value.trimmingCharacters(in: .whitespaces)
        if !result.contains(where: { $0.lowercased() == value.lowercased() }) {
            result.append(value)
        }
    }
    return result
}

private let vgCyrillicToLatin: [Character: String] = ["а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "yo", "ж": "zh", "з": "z", "и": "i", "й": "y", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "shch", "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya"]

/// The text in Latin letters (Кино → Kino); unchanged when it has no Cyrillic.
func vgToLatin(_ text: String) -> String {
    guard text.unicodeScalars.contains(where: { (0x0400 ... 0x04FF).contains($0.value) }) else {
        return text
    }
    var result = ""
    for character in text {
        let lower = Character(character.lowercased())
        if let latin = vgCyrillicToLatin[lower] {
            result += character.isUppercase ? latin.capitalized : latin
        } else {
            result.append(character)
        }
    }
    return result
}

/// The text in Cyrillic letters (Vintage → Винтаге): a rough reading, used only to search.
func vgToCyrillic(_ text: String) -> String {
    guard !text.unicodeScalars.contains(where: { (0x0400 ... 0x04FF).contains($0.value) }), text.contains(where: { $0.isLetter }) else {
        return text
    }
    let pairs: [(String, String)] = [("shch", "щ"), ("sch", "щ"), ("zh", "ж"), ("kh", "х"), ("ch", "ч"), ("sh", "ш"), ("ts", "ц"), ("yu", "ю"), ("ya", "я"), ("yo", "ё"), ("ye", "е"), ("ee", "и"), ("oo", "у"), ("ph", "ф"), ("th", "т"), ("a", "а"), ("b", "б"), ("c", "к"), ("d", "д"), ("e", "е"), ("f", "ф"), ("g", "г"), ("h", "х"), ("i", "и"), ("j", "дж"), ("k", "к"), ("l", "л"), ("m", "м"), ("n", "н"), ("o", "о"), ("p", "п"), ("q", "к"), ("r", "р"), ("s", "с"), ("t", "т"), ("u", "у"), ("v", "в"), ("w", "в"), ("x", "кс"), ("y", "й"), ("z", "з")]
    var result = ""
    var rest = Substring(text)
    while !rest.isEmpty {
        let lower = rest.lowercased()
        var matched = false
        for (latin, cyrillic) in pairs where lower.hasPrefix(latin) {
            let isUpper = rest.first?.isUppercase == true
            result += isUpper ? cyrillic.capitalized : cyrillic
            rest = rest.dropFirst(latin.count)
            matched = true
            break
        }
        if !matched {
            result.append(rest.removeFirst())
        }
    }
    return result
}

// MARK: VGRAM — found lyrics must be of this very song (item 212): a song with the same name by someone else ("Мастер"
// by another band) is not taken. The performer must match (also across alphabets: «Ленинград» is Leningrad) and the
// length must be close; with no performer known, only a song of almost the same length counts.
private func vgArtistKey(_ text: String) -> String {
    let map: [Character: String] = ["а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e", "ж": "zh", "з": "z", "и": "i", "й": "i", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f", "х": "h", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "sch", "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya"]
    var result = ""
    for character in text.lowercased() {
        if let latin = map[character] {
            result += latin
        } else if character.isLetter || character.isNumber {
            result.append(character)
        }
    }
    return result.replacingOccurrences(of: "y", with: "i").replacingOccurrences(of: "j", with: "i")
}

private func vgArtistParts(_ text: String) -> [String] {
    var parts = [text.lowercased()]
    for separator in [",", "&", ";", " feat", " ft.", " ft ", " x ", " и ", " and ", "/", "+"] {
        parts = parts.flatMap { $0.components(separatedBy: separator) }
    }
    return parts.map(vgArtistKey).filter { $0.count >= 2 }
}

func vgSameArtist(_ candidate: String, _ expected: String) -> Bool {
    let a = vgArtistKey(candidate)
    let b = vgArtistKey(expected)
    if a.isEmpty || b.isEmpty {
        return false
    }
    if a == b || (b.count >= 4 && a.contains(b)) || (a.count >= 4 && b.contains(a)) {
        return true
    }
    let left = vgArtistParts(candidate)
    let right = vgArtistParts(expected)
    if left.contains(where: { part in right.contains(part) }) {
        return true
    }
    // MARK: VGRAM — item 263: the same name read across alphabets (Vintage and «Винтаж» differ by a letter or two)
    return a.count >= 5 && b.count >= 5 && vgSimilarity(a, b) >= 0.7
}

/// How alike two names are, 0…1 (by edit distance).
private func vgSimilarity(_ a: String, _ b: String) -> Double {
    let x = Array(a)
    let y = Array(b)
    if x.isEmpty || y.isEmpty {
        return 0.0
    }
    var previous = Array(0 ... y.count)
    for i in 1 ... x.count {
        var current = [i] + Array(repeating: 0, count: y.count)
        for j in 1 ... y.count {
            current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
        }
        previous = current
    }
    return 1.0 - Double(previous[y.count]) / Double(max(x.count, y.count))
}

// MARK: VGRAM — item 252: lines light up in time only when the found lyrics are of a version of the same length (±3 s).
// Another version (a remix, a radio edit, a longer intro) of almost the same length still runs early or late all the
// way through, so its words are shown without times: right words, no wrong highlighting.
let vgSyncedLengthTolerance: Double = 3.0

// MARK: VGRAM — item 319: a long pause without singing shows three dots, like Apple Music; they fill while it lasts
func vgWithInterludeDots(_ lines: [VGLyricsLine]) -> [VGLyricsLine] {
    guard lines.count > 1, lines.allSatisfy({ $0.time != nil }) else {
        return lines
    }
    let dots = "•••"
    var result: [VGLyricsLine] = []
    if let first = lines.first?.time, first > 7.0 {
        result.append(VGLyricsLine(time: 0.5, text: dots, words: [VGLyricsWord(text: dots, time: 0.5)]))
    }
    for (i, line) in lines.enumerated() {
        result.append(line)
        guard i + 1 < lines.count, let start = line.time, let next = lines[i + 1].time, line.text != dots, lines[i + 1].text != dots else {
            continue
        }
        // when this line is over: its last word's start plus a little, or its length in singing pace
        let letters = Double(line.words.reduce(0) { $0 + $1.text.count + 1 })
        var end = start + 0.6 + letters * 0.085
        if let sungEnd = line.words.last?.end, sungEnd > start {
            end = sungEnd
        } else if let lastWord = line.words.last?.time, lastWord > start {
            end = max(end, lastWord + 0.8)
        }
        if next - end > 6.0 {
            result.append(VGLyricsLine(time: end, text: dots, words: [VGLyricsWord(text: dots, time: end)]))
        }
    }
    return result
}

func vgLyricsWithoutTimes(_ lines: [VGLyricsLine]) -> [VGLyricsLine] {
    return lines.map { line in
        VGLyricsLine(time: nil, text: line.text, words: line.words.map { VGLyricsWord(text: $0.text, time: nil) })
    }
}

/// Synced lyrics as they are when their length fits the file, otherwise the same words without times.
private func vgFitLyrics(_ lines: [VGLyricsLine], candidateDuration: Double, duration: Double) -> [VGLyricsLine] {
    guard lines.first?.time != nil else {
        return lines
    }
    if duration > 1.0 && candidateDuration > 1.0 && abs(candidateDuration - duration) <= vgSyncedLengthTolerance {
        return lines
    }
    if vgLyricsTempoVariant && duration > 1.0 && candidateDuration > 1.0 {
        let ratio = duration / candidateDuration
        if ratio >= 0.62 && ratio <= 1.6 {
            return lines.map { line in
                VGLyricsLine(time: line.time.map { $0 * ratio }, text: line.text, words: line.words.map { word in
                    VGLyricsWord(text: word.text, time: word.time.map { $0 * ratio }, end: word.end.map { $0 * ratio })
                })
            }
        }
    }
    return vgLyricsWithoutTimes(lines)
}

/// Whether a found song is this song: the same performer and about the same length.
private func vgLyricsMatch(candidateArtist: String, candidateDuration: Double, expectedArtist: String, duration: Double) -> Bool {
    let lengthKnown = duration > 1.0 && candidateDuration > 1.0
    let difference = lengthKnown ? abs(candidateDuration - duration) : 0.0
    if expectedArtist.trimmingCharacters(in: .whitespaces).isEmpty {
        return lengthKnown && difference <= 5.0
    }
    if lengthKnown && difference > 12.0 {
        // A sped-up or slowed version: the original by the same performer, whatever its length (item 270)
        let ratio = duration / candidateDuration
        if vgLyricsTempoVariant && ratio >= 0.62 && ratio <= 1.6 {
            return vgSameArtist(candidateArtist, expectedArtist)
        }
        return false
    }
    // MARK: VGRAM — item 263: found by its title, of the very same length (±2 s): this song, whatever the alphabet of
    // the performer's name
    if lengthKnown && difference <= 2.0 {
        return true
    }
    return vgSameArtist(candidateArtist, expectedArtist)
}

private func vgLyricsRequest(_ url: URL?, headers: [String: String] = [:], completion: @escaping (Any?) -> Void) {
    guard let url else {
        DispatchQueue.main.async { completion(nil) }
        return
    }
    var request = URLRequest(url: url)
    request.timeoutInterval = 10.0
    request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) VGRAM", forHTTPHeaderField: "User-Agent")
    for (key, value) in headers {
        request.setValue(value, forHTTPHeaderField: key)
    }
    URLSession.shared.dataTask(with: request, completionHandler: { data, _, _ in
        let object = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        DispatchQueue.main.async { completion(object) }
    }).resume()
}

/// NetEase Cloud Music: the song closest in length.
private func vgNetEaseFindSong(query: String, expectedArtist: String, duration: Double, completion: @escaping ((id: Int64, length: Double)?) -> Void) {
    guard !query.isEmpty else {
        completion(nil)
        return
    }
    var components = URLComponents(string: "https://music.163.com/api/search/get")
    components?.queryItems = [URLQueryItem(name: "s", value: query), URLQueryItem(name: "type", value: "1"), URLQueryItem(name: "limit", value: "6")]
    vgLyricsRequest(components?.url, headers: ["Referer": "https://music.163.com/"], completion: { result in
        guard let root = result as? [String: Any], let songs = (root["result"] as? [String: Any])?["songs"] as? [[String: Any]], !songs.isEmpty else {
            completion(nil)
            return
        }
        var best: (id: Int64, difference: Double, length: Double)?
        for song in songs {
            guard let id = (song["id"] as? NSNumber)?.int64Value else {
                continue
            }
            let length = ((song["duration"] as? NSNumber)?.doubleValue ?? 0.0) / 1000.0
            let names = ((song["artists"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }.joined(separator: ", ")
            guard vgLyricsMatch(candidateArtist: names, candidateDuration: length, expectedArtist: expectedArtist, duration: duration) else {
                continue
            }
            let difference = (duration > 1.0 && length > 1.0) ? abs(length - duration) : 1000.0
            if best == nil || difference < best!.difference {
                best = (id, difference, length)
            }
        }
        // Another song with the same name is far off in length
        guard let chosen = best, chosen.difference < 15.0 || duration <= 1.0 else {
            completion(nil)
            return
        }
        completion((chosen.id, chosen.length))
    })
}

// MARK: VGRAM — word-by-word lyrics: NetEase's «yrc» gives every word its own start and length
// ("[16210,3460](16210,670,0)Tell (16880,410,0)me"), so the fill follows the singing, not the gap to the next line
func vgParseYrc(_ text: String) -> [VGLyricsLine] {
    var lines: [VGLyricsLine] = []
    for raw in text.components(separatedBy: .newlines) {
        let row = raw.trimmingCharacters(in: .whitespaces)
        guard row.hasPrefix("["), let close = row.firstIndex(of: "]") else {
            continue
        }
        let head = row[row.index(after: row.startIndex) ..< close].split(separator: ",")
        guard let stamp = head.first, let lineStartMs = Double(stamp), lineStartMs.isFinite, lineStartMs >= 0.0 else {
            continue
        }
        let body = String(row[row.index(after: close)...])
        // Split into (timing, words) pieces; a timing tag is "(digits,digits[,digits])"
        let pattern = try? NSRegularExpression(pattern: "\\((\\d+),(\\d+)(?:,\\d+)?\\)", options: [])
        let ns = body as NSString
        let matches = pattern?.matches(in: body, options: [], range: NSRange(location: 0, length: ns.length)) ?? []
        var words: [VGLyricsWord] = []
        var plain = ""
        var lastEndedWithSpace = true
        for (n, match) in matches.enumerated() {
            let chunkStart = match.range.location + match.range.length
            let chunkEnd = n + 1 < matches.count ? matches[n + 1].range.location : ns.length
            guard chunkEnd >= chunkStart else {
                continue
            }
            let chunk = ns.substring(with: NSRange(location: chunkStart, length: chunkEnd - chunkStart))
            let startMs = Double(ns.substring(with: match.range(at: 1))) ?? lineStartMs
            let durationMs = Double(ns.substring(with: match.range(at: 2))) ?? 0.0
            guard startMs.isFinite, durationMs.isFinite else { continue }
            let end = durationMs > 0.0 ? (startMs + durationMs) / 1000.0 : nil
            plain += chunk
            let trimmed = chunk.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                if !words.isEmpty, !lastEndedWithSpace, !chunk.hasPrefix(" ") {
                    // a syllable of the same word: it joins the word, which keeps the first syllable's start
                    let last = words[words.count - 1]
                    words[words.count - 1] = VGLyricsWord(text: last.text + trimmed, time: last.time, end: end)
                } else {
                    words.append(VGLyricsWord(text: trimmed, time: startMs / 1000.0, end: end))
                }
            }
            if !chunk.isEmpty {
                lastEndedWithSpace = chunk.hasSuffix(" ")
            }
        }
        let text = plain.trimmingCharacters(in: .whitespaces)
        if text.isEmpty || text.contains(" : ") || text.contains("作词") || text.contains("作曲") || text.contains("编曲") {
            continue
        }
        lines.append(VGLyricsLine(time: lineStartMs / 1000.0, text: text, words: words))
    }
    lines.sort(by: { ($0.time ?? 0.0) < ($1.time ?? 0.0) })
    return lines
}

/// NetEase Cloud Music: its lines with times, word by word when it has them.
private func vgFetchNetEaseLyrics(query: String, expectedArtist: String, duration: Double, completion: @escaping ([VGLyricsLine]) -> Void) {
    vgNetEaseFindSong(query: query, expectedArtist: expectedArtist, duration: duration, completion: { found in
        guard let chosen = found else {
            completion([])
            return
        }
        var lyricComponents = URLComponents(string: "https://music.163.com/api/song/lyric/v1")
        lyricComponents?.queryItems = [URLQueryItem(name: "id", value: "\(chosen.id)"), URLQueryItem(name: "lv", value: "1"), URLQueryItem(name: "kv", value: "1"), URLQueryItem(name: "tv", value: "-1"), URLQueryItem(name: "yv", value: "1")]
        vgLyricsRequest(lyricComponents?.url, headers: ["Referer": "https://music.163.com/"], completion: { result in
            guard let root = result as? [String: Any] else {
                completion([])
                return
            }
            if let yrc = (root["yrc"] as? [String: Any])?["lyric"] as? String {
                let wordLines = vgParseYrc(yrc)
                if wordLines.count > 2 {
                    completion(vgFitLyrics(wordLines, candidateDuration: chosen.length, duration: duration))
                    return
                }
            }
            guard let lrc = (root["lrc"] as? [String: Any])?["lyric"] as? String else {
                completion([])
                return
            }
            // Credits at the start ("作词 : …") are not words of the song
            let lines = vgParseLyrics(synced: lrc, plain: nil).filter { line in
                return !(line.text.contains(" : ") || line.text.contains("作词") || line.text.contains("作曲") || line.text.contains("编曲"))
            }
            // Only a version of the same length keeps its times (item 252)
            completion(lines.first?.time != nil && lines.count > 2 ? vgFitLyrics(lines, candidateDuration: chosen.length, duration: duration) : [])
        })
    })
}

private func vgLyricsKey(_ text: String) -> String {
    return String(text.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) }.map(Character.init))
}

private func vgHasWordTimes(_ lines: [VGLyricsLine]) -> Bool {
    let timed = lines.filter { line in line.words.count > 1 && line.words.contains(where: { $0.time != nil && $0.time != line.time }) }
    return timed.count * 3 >= max(1, lines.count)
}

/// MARK: VGRAM — lyrics with line times only get word times from NetEase's word-by-word lyrics of the same song,
/// when the two have the same lines; NetEase's times are moved to the found lines' clock.
private func vgAddWordTimes(_ lines: [VGLyricsLine], queries: [String], expectedArtist: String, duration: Double, completion: @escaping ([VGLyricsLine]) -> Void) {
    guard lines.count > 2, lines.first?.time != nil, !vgHasWordTimes(lines), !queries.isEmpty else {
        completion(lines)
        return
    }
    func attempt(_ index: Int) {
        guard index < queries.count, index < 3 else {
            completion(lines)
            return
        }
        vgFetchNetEaseLyrics(query: queries[index], expectedArtist: expectedArtist, duration: duration, completion: { found in
            guard vgHasWordTimes(found) else {
                attempt(index + 1)
                return
            }
            var foundKeys: [String: [VGLyricsLine]] = [:]
            for line in found {
                foundKeys[vgLyricsKey(line.text), default: []].append(line)
            }
            var used: [String: Int] = [:]
            var merged: [VGLyricsLine] = []
            var matched = 0
            for line in lines {
                let key = vgLyricsKey(line.text)
                let n = used[key] ?? 0
                if let candidates = foundKeys[key], n < candidates.count, let lineTime = line.time, let candidateTime = candidates[n].time {
                    used[key] = n + 1
                    matched += 1
                    let shift = lineTime - candidateTime
                    merged.append(VGLyricsLine(time: lineTime, text: line.text, words: candidates[n].words.map { word in
                        VGLyricsWord(text: word.text, time: word.time.map { $0 + shift }, end: word.end.map { $0 + shift })
                    }))
                } else {
                    merged.append(line)
                }
            }
            guard matched * 10 >= lines.count * 6 else {
                attempt(index + 1)
                return
            }
            completion(merged)
        })
    }
    attempt(0)
}

/// lyrics.ovh: the words without times.
private func vgFetchLyricsOvh(title: String, artist: String, completion: @escaping ([VGLyricsLine]) -> Void) {
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "/?#")
    guard !title.isEmpty, !artist.isEmpty, let a = artist.addingPercentEncoding(withAllowedCharacters: allowed), let t = title.addingPercentEncoding(withAllowedCharacters: allowed) else {
        completion([])
        return
    }
    vgLyricsRequest(URL(string: "https://api.lyrics.ovh/v1/\(a)/\(t)"), completion: { result in
        guard let text = (result as? [String: Any])?["lyrics"] as? String else {
            completion([])
            return
        }
        var rows = text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        if let first = rows.first, first.hasPrefix("Paroles de la chanson") {
            rows.removeFirst()
        }
        let lines = rows.map { $0.trimmingCharacters(in: .whitespaces) }.map { row in
            return VGLyricsLine(time: nil, text: row, words: row.split(separator: " ").map { VGLyricsWord(text: String($0), time: nil) })
        }
        completion(lines.filter { !$0.text.isEmpty }.count > 2 ? lines : [])
    })
}

private func vgFetchLyricsOnce(title: String, artist: String, expectedArtist: String, duration: Double, completion: @escaping ([VGLyricsLine]) -> Void) {
    func request(_ path: String, _ items: [URLQueryItem], _ handler: @escaping (Any?) -> Void) {
        var components = URLComponents(string: "https://lrclib.net" + path)
        components?.queryItems = items
        guard let url = components?.url else {
            handler(nil)
            return
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.timeoutInterval = 12.0
        urlRequest.setValue("VGRAM (https://github.com/vadrop/VGRAM)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: urlRequest, completionHandler: { data, _, _ in
            handler(data.flatMap { try? JSONSerialization.jsonObject(with: $0) })
        }).resume()
    }
    var items = [URLQueryItem(name: "track_name", value: title)]
    if !artist.isEmpty {
        items.append(URLQueryItem(name: "artist_name", value: artist))
    }
    var exactItems = items
    if duration > 1.0 {
        exactItems.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))"))
    }
    request("/api/get", exactItems, { result in
        if let object = result as? [String: Any], vgLyricsMatch(candidateArtist: (object["artistName"] as? String) ?? "", candidateDuration: (object["duration"] as? NSNumber)?.doubleValue ?? 0.0, expectedArtist: expectedArtist, duration: duration) {
            let lines = vgFitLyrics(vgParseLyrics(synced: object["syncedLyrics"] as? String, plain: object["plainLyrics"] as? String), candidateDuration: (object["duration"] as? NSNumber)?.doubleValue ?? 0.0, duration: duration)
            if !lines.isEmpty {
                DispatchQueue.main.async { completion(lines) }
                return
            }
        }
        request("/api/search", items, { result in
            let best = vgPickLrclib(result, expectedArtist: expectedArtist, duration: duration)
            DispatchQueue.main.async { completion(best) }
        })
    })
}

/// LRCLIB's free-text search (item 263): any words of the title and the performer, in any order and alphabet.
private func vgFetchLyricsQuery(_ query: String, expectedArtist: String, duration: Double, completion: @escaping ([VGLyricsLine]) -> Void) {
    var components = URLComponents(string: "https://lrclib.net/api/search")
    components?.queryItems = [URLQueryItem(name: "q", value: query)]
    guard let url = components?.url else {
        completion([])
        return
    }
    var urlRequest = URLRequest(url: url)
    urlRequest.timeoutInterval = 12.0
    urlRequest.setValue("VGRAM (https://github.com/vadrop/VGRAM)", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: urlRequest, completionHandler: { data, _, _ in
        let result = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let best = vgPickLrclib(result, expectedArtist: expectedArtist, duration: duration)
        DispatchQueue.main.async { completion(best) }
    }).resume()
}

/// Of LRCLIB's results: the synced version of this song closest in length, else its plain words.
private func vgPickLrclib(_ result: Any?, expectedArtist: String, duration: Double) -> [VGLyricsLine] {
    var best: [VGLyricsLine] = []
    // MARK: VGRAM — of several versions, the synced one closest in length to the file (item 206): another
    // version (a radio edit, a longer intro) runs early or late all the way through
    var bestSynced: [VGLyricsLine] = []
    var bestDifference = Double.greatestFiniteMagnitude
    if let list = result as? [[String: Any]] {
        for object in list {
            let length = (object["duration"] as? NSNumber)?.doubleValue ?? 0.0
            guard vgLyricsMatch(candidateArtist: (object["artistName"] as? String) ?? "", candidateDuration: length, expectedArtist: expectedArtist, duration: duration) else {
                continue
            }
            let lines = vgFitLyrics(vgParseLyrics(synced: object["syncedLyrics"] as? String, plain: object["plainLyrics"] as? String), candidateDuration: length, duration: duration)
            if lines.first?.time != nil {
                let difference = (duration > 1.0 && length > 1.0) ? abs(length - duration) : 1000.0
                if bestSynced.isEmpty || difference < bestDifference {
                    bestSynced = lines
                    bestDifference = difference
                }
            } else if best.isEmpty {
                best = lines
            }
        }
    }
    if !bestSynced.isEmpty {
        best = bestSynced
    }
    return best
}

// MARK: VGRAM — the song's file on the phone (downloaded first when needed), for the beat and the recognised words
func vgSongFilePath(context: AccountContext, fileReference: FileMediaReference, completion: @escaping (String) -> Void) -> Disposable {
    let file = fileReference.media
    let fetch = freeMediaFileInteractiveFetched(account: context.account, userLocation: .other, fileReference: fileReference).start()
    let data = (context.engine.resources.data(resource: EngineMediaResource(file.resource))
    |> filter { $0.isComplete }
    |> take(1)
    |> deliverOnMainQueue).start(next: { data in
        var ext = (file.fileName as NSString?)?.pathExtension.lowercased() ?? ""
        if ext.isEmpty {
            ext = file.mimeType.contains("mpeg") ? "mp3" : "m4a"
        }
        let path = NSTemporaryDirectory() + "vgsong-\(file.fileId.id).\(ext)"
        if !FileManager.default.fileExists(atPath: path) {
            let _ = try? FileManager.default.copyItem(atPath: data.path, toPath: path)
        }
        completion(path)
    })
    return ActionDisposable {
        fetch.dispose()
        data.dispose()
    }
}

struct VGBeat: Codable {
    let time: Double
    let strength: Double
}

/// The song's strong beats (item 175), found on the phone: the audio is decoded once, the bass is kept with a simple
/// low-pass filter, and a beat is where the bass energy jumps well above its last second. Beats closer than a quarter
/// of a second are merged.
func vgDetectBeats(path: String) -> [VGBeat] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else {
        return []
    }
    let sampleRate: Double = 11025.0
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false
    ])
    guard reader.canAdd(output) else {
        return []
    }
    reader.add(output)
    guard reader.startReading() else {
        return []
    }
    let window = 256
    var energies: [Double] = []
    var filtered: Double = 0.0
    var accumulator: Double = 0.0
    var count = 0
    while let buffer = output.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else {
            continue
        }
        let length = CMBlockBufferGetDataLength(block)
        var bytes = [Int16](repeating: 0, count: length / 2)
        let _ = bytes.withUnsafeMutableBytes { pointer in
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: pointer.baseAddress!)
        }
        for sample in bytes {
            filtered += 0.06 * (Double(sample) / 32768.0 - filtered)
            accumulator += filtered * filtered
            count += 1
            if count == window {
                energies.append(accumulator / Double(window))
                accumulator = 0.0
                count = 0
            }
        }
        if energies.count > 60 * 60 * 43 {
            break
        }
    }
    let frame = Double(window) / sampleRate
    let history = Int(1.0 / frame)
    var beats: [VGBeat] = []
    var lastBeat = -1.0
    var runningSum = 0.0
    let peak = max(energies.max() ?? 0.0, 1e-9)
    for (i, energy) in energies.enumerated() {
        runningSum += energy
        if i >= history {
            runningSum -= energies[i - history]
        }
        guard i >= history / 2 else {
            continue
        }
        let average = runningSum / Double(min(i + 1, history))
        let time = Double(i) * frame
        if energy > average * 1.45, energy > peak * 0.04, time - lastBeat > 0.25 {
            let previous = i > 0 ? energies[i - 1] : 0.0
            if energy >= previous {
                beats.append(VGBeat(time: time, strength: min(1.0, energy / max(average * 3.0, 1e-9))))
                lastBeat = time
            }
        }
    }
    return beats
}

func vgVivid(_ color: UIColor, brightness minBrightness: CGFloat = 0.42) -> UIColor {
    var hue: CGFloat = 0.0
    var saturation: CGFloat = 0.0
    var brightness: CGFloat = 0.0
    var alpha: CGFloat = 0.0
    guard color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
        return color
    }
    return UIColor(hue: hue, saturation: min(1.0, saturation * 1.25 + 0.08), brightness: min(0.82, max(minBrightness, brightness)), alpha: 1.0)
}

/// Four colours of a cover (its corners), made a little brighter, for the living background.
func vgCoverPalette(_ image: UIImage) -> [UIColor] {
    let rects = [CGRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5), CGRect(x: 0.0, y: 0.5, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)]
    return rects.compactMap { vgAverageColor(image, rect: $0) }.map { vgVivid($0) }
}

private final class VGPlayerButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let dx = max(0, (44 - bounds.width) / 2)
        let dy = max(0, (44 - bounds.height) / 2)
        return bounds.insetBy(dx:-dx, dy:-dy).contains(point)
    }
}

final class VGPlayerViewController: UIViewController {
    private let context: AccountContext
    var closeAll: (() -> Void)?

    private let backgroundImageView = UIImageView()
    // MARK: VGRAM — no live blur over the moving colour spots (item 218): the spots are soft gradients already, and a
    // full-screen blur over moving layers was redrawn every frame and heated the phone; a dark veil keeps the text readable
    private let backgroundBlur = UIView()
    private let tintLayer = CALayer()
    // The living background like Apple Music: big soft colour spots from the cover drift slowly and pulse to the beat
    private let blobsView = UIView()
    private var blobLayers: [CAGradientLayer] = []
    private var beats: [VGBeat] = []
    private var beatsKey: String?
    private var beatDisposable: Disposable?
    private var lastHapticTime: Double = -1.0
    private var haptic: UIImpactFeedbackGenerator?
    private let grabber = UIView()
    private let lyricFade = CAGradientLayer()
    private let spectrum = VGFrequencyStrip()
    private let spectralSubscription = MetaDisposable()


    private var cuts: [ObjectIdentifier: VGQuartz] = [:]
    private var coverImage: UIImage?
    private func decoratePlayer() {
        let buttons: [UIView] = [starButton, downloadButton, moreButton, previousButton, playButton, nextButton, lyricsButton, routeButton, queueButton, karaokeButton, hapticsButton]
        for control in buttons + [smallCover, bigCover] {
            let key = ObjectIdentifier(control)
            let cut = cuts[key] ?? VGQuartz()
            cuts[key] = cut
            let cover = control is UIImageView
            if cover && self.coverImage == nil {
                cut.layer.removeFromSuperlayer()
                continue
            }
            let radius = cover ? control.layer.cornerRadius : min(control.bounds.width, control.bounds.height) / 2
            cut.attach(control.layer, size:control.bounds.size, radius:radius, dark:true, weight:control === playButton ? 1.16 : 1, surface:cover ? .media : .control)
            cut.layer.zPosition = cover ? 1 : 0
        }
        let ink = VGQuartz.enabled ? VGQuartz.tint(VGQuartz.color, dark:true) : UIColor.white
        self.volumeView.tintColor = ink
        self.routeButton.tintColor = ink
        self.grabber.backgroundColor = ink.withAlphaComponent(0.66)
    }
    @objc private func playerThemeChanged() {
        self.applyArt(self.coverImage, seed:self.loadedKey ?? "")
        self.view.setNeedsLayout()
    }
    private let smallCover = UIImageView()
    private let bigCover = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let starButton = VGPlayerButton(type: .system)
    private let downloadButton = VGPlayerButton(type: .system) // MARK: VGRAM — item 255
    private var currentMessage: EngineRawMessage?
    private var vgDownloadsObserver: NSObjectProtocol?
    private let moreButton = VGPlayerButton(type: .system)

    private let lyricsScroll = UIScrollView()
    private let focusButton = VGPlayerButton(type: .system)
    private var lyricsOnly = false
    override var prefersStatusBarHidden: Bool { return self.lyricsOnly }

    @objc private func toggleLyricsOnly() {
        self.setLyricsOnly(!self.lyricsOnly)
    }

    private func configureFocusButton() {
        let collapse = self.lyricsOnly
        self.symbolButton(self.focusButton, collapse ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", size: 16)
        self.focusButton.accessibilityLabel = collapse ? (self.ru ? "Показать плеер" : "Show player") : (self.ru ? "Только текст" : "Lyrics only")
    }

    private func setLyricsOnly(_ enabled: Bool) {
        guard enabled != self.lyricsOnly, !enabled || (!self.lines.isEmpty && !self.lyricsScroll.isHidden) else { return }
        let scroll = self.lyricsScroll
        let anchor = self.lineLabels.min { abs($0.center.y - scroll.bounds.midY) < abs($1.center.y - scroll.bounds.midY) }
        let oldY = anchor.map { scroll.convert($0.center, to: self.view).y }
        self.lyricsOnly = enabled
        self.configureFocusButton()
        self.hintLabel.isHidden = enabled
        self.setNeedsStatusBarAppearanceUpdate()
        self.view.setNeedsLayout()
        self.view.layoutIfNeeded()
        if let anchor, let oldY {
            let y = scroll.contentOffset.y + scroll.convert(anchor.center, to: self.view).y - oldY
            scroll.contentOffset.y = max(0, min(y, scroll.contentSize.height - scroll.bounds.height))
        }
        let chrome: [UIView] = [grabber, smallCover, bigCover, titleLabel, artistLabel, starButton, moreButton,
            downloadButton, statusLabel, queueTable, progressSlider, spectrum, elapsedLabel, remainingLabel,
            losslessLabel, previousButton, playButton, nextButton, shuffleButton, repeatButton, volumeView,
            volumeLow, volumeHigh, lyricsButton, routeButton, queueButton, karaokeButton, hapticsButton]
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            for control in chrome {
                control.alpha = enabled ? 0 : 1
                control.accessibilityElementsHidden = enabled
            }
        })
    }

    private var vgLyricsViewport = CGSize.zero
    private let statusLabel = UILabel()
    private var lineLabels: [UILabel] = []
    private let hintLabel = UILabel()
    // MARK: VGRAM — item 319: backing vocals and the translation, small under each line
    private var subLabels: [Int: UILabel] = [:]
    private var backingTexts: [Int: String] = [:]
    private var mainTexts: [Int: String] = [:]
    private var translatedTexts: [Int: String] = [:]
    private var showsTranslation = false
    private var translationDisposable: Disposable?
    private var currentPalette: [UIColor] = []
    private var paletteTimer: Foundation.Timer?
    private var paletteShift = 0
    private var lines: [VGLyricsLine] = []
    private var currentIndex: Int = -2
    private var followLine = true
    private var timingGeneration = 0
    private var songTitle = ""
    private var songArtist = ""
    // MARK: VGRAM — the player opens on the cover (item 190); lyrics and the queue are modes of the same screen
    private var lyricsMode = false
    private var queueMode = false
    private let queueTable = UITableView(frame: .zero, style: .plain)
    private var queueItems: [EngineRawMessage] = []
    private var queueDisposable: Disposable?
    private var queueLoadedFor: String?
    private var queueLoading = false
    private var playlistLocation: PeerMessagesPlaylistLocation?
    private var currentMessageId: EngineMessage.Id?

    private let progressSlider = VGMediaSlider()
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    // MARK: VGRAM — item 270 (from AyuGram build-223501): a Lossless badge while a FLAC file plays, the play order and
    // repeat in «…», and holding next or previous skips through the song
    private let losslessLabel = UILabel()
    private var playOrder: MusicPlaybackSettingsOrder = .regular
    private var playLooping: MusicPlaybackSettingsLooping = .none
    private var skimTimer: Foundation.Timer?
    private let shuffleButton = VGPlayerButton(type: .system)
    private let repeatButton = VGPlayerButton(type: .system)
    private let previousButton = VGPlayerButton(type: .system)
    private let playButton = VGPlayerButton(type: .system)
    private let nextButton = VGPlayerButton(type: .system)
    private let volumeView = MPVolumeView()
    private let volumeLow = UIImageView()
    private let volumeHigh = UIImageView()
    private let lyricsButton = VGPlayerButton(type: .system)
    private let routeButton = AVRoutePickerView()
    private let queueButton = VGPlayerButton(type: .system)
    private let karaokeButton = VGPlayerButton(type: .system)
    private let hapticsButton = VGPlayerButton(type: .system)

    private var stateDisposable: Disposable?
    private var artDisposable: Disposable?
    private var displayLink: CADisplayLink?
    private var status: MediaPlayerStatus?
    private var loadedKey: String?
    private var currentFileReference: FileMediaReference?
    /// item 275: the key of lyrics that are laid out by length for now (the heard timing may replace them)
    private var evenTimedKey: String?
    private var recognitionDisposable: Disposable?
    private var recognizedLyrics = false
    private var isScrubbing = false
    private var userScrolledAt: Double = 0.0
    private let ru: Bool

    init(context: AccountContext) {
        self.context = context
        self.ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .coverVertical
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.spectralSubscription.dispose()
        self.alignCancel?()
        self.translationDisposable?.dispose()
        self.paletteTimer?.invalidate()
        if let vgDownloadsObserver = self.vgDownloadsObserver {
            NotificationCenter.default.removeObserver(vgDownloadsObserver)
        }
        self.stateDisposable?.dispose()
        self.artDisposable?.dispose()
        self.recognitionDisposable?.dispose()
        self.beatDisposable?.dispose()
        self.queueDisposable?.dispose()
        self.displayLink?.invalidate()
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return .allButUpsideDown
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    private func symbolButton(_ button: UIButton, _ name: String, size: CGFloat, weight: UIImage.SymbolWeight = .semibold) {
        button.setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight)), for: .normal)
        button.tintColor = .white
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector:#selector(playerThemeChanged), name:VGQuartz.changed, object:nil)
        NotificationCenter.default.addObserver(self, selector:#selector(duetSessionChanged), name:VGDuet.changed, object:nil)
        self.view.backgroundColor = UIColor(white: 0.08, alpha: 1.0)
        self.view.clipsToBounds = true

        self.backgroundImageView.contentMode = .scaleAspectFill
        self.backgroundImageView.transform = CGAffineTransform(scaleX: 1.6, y: 1.6)
        self.view.addSubview(self.backgroundImageView)
        self.view.addSubview(self.backgroundBlur)
        self.backgroundImageView.alpha = 0.55
        self.blobsView.isUserInteractionEnabled = false
        self.view.addSubview(self.blobsView)
        for _ in 0 ..< 5 {
            let blob = CAGradientLayer()
            blob.type = .radial
            blob.startPoint = CGPoint(x: 0.5, y: 0.5)
            blob.endPoint = CGPoint(x: 1.0, y: 1.0)
            self.blobsView.layer.addSublayer(blob)
            self.blobLayers.append(blob)
        }
        // Keep contrast constant across the text. Only the soft lights behind it move.
        self.tintLayer.backgroundColor = UIColor(white: 0.0, alpha: 0.39).cgColor
        self.view.layer.addSublayer(self.tintLayer)

        self.grabber.backgroundColor = UIColor(white: 1.0, alpha: 0.4)
        self.grabber.layer.cornerRadius = 2.5
        self.view.addSubview(self.grabber)

        for cover in [self.smallCover, self.bigCover] {
            cover.contentMode = .scaleAspectFill
            cover.clipsToBounds = true
            cover.backgroundColor = UIColor(white: 1.0, alpha: 0.12)
            cover.layer.cornerCurve = .continuous
            self.view.addSubview(cover)
        }
        self.smallCover.layer.cornerRadius = 8.0
        self.bigCover.layer.cornerRadius = 14.0

        self.titleLabel.font = .systemFont(ofSize: 17.0, weight: .semibold)
        self.titleLabel.textColor = .white
        self.artistLabel.font = .systemFont(ofSize: 15.0, weight: .regular)
        self.artistLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        self.view.addSubview(self.titleLabel)
        self.view.addSubview(self.artistLabel)

        self.symbolButton(self.starButton, "star", size: 20.0)
        self.starButton.addTarget(self, action: #selector(self.starPressed), for: .touchUpInside)
        self.symbolButton(self.downloadButton, "arrow.down.circle", size: 20.0)
        self.downloadButton.addTarget(self, action: #selector(self.downloadPressed), for: .touchUpInside)
        self.view.addSubview(self.downloadButton)
        self.vgDownloadsObserver = NotificationCenter.default.addObserver(forName: VGDownloads.changed, object: nil, queue: .main, using: { [weak self] _ in
            self?.updateDownloadButton()
        })
        self.symbolButton(self.moreButton, "ellipsis", size: 20.0, weight: .bold)
        self.moreButton.showsMenuAsPrimaryAction = true
        self.view.addSubview(self.starButton)
        self.view.addSubview(self.moreButton)

        self.lyricsScroll.showsVerticalScrollIndicator = false
        self.lyricsScroll.alwaysBounceVertical = true
        self.lyricsScroll.delegate = self
        self.view.addSubview(self.lyricsScroll)
        self.lyricFade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        self.lyricFade.locations = [0, 0.14, 0.78, 1]
        self.lyricsScroll.layer.mask = self.lyricFade
        self.statusLabel.font = .systemFont(ofSize: 20.0, weight: .semibold)
        self.statusLabel.textColor = UIColor(white: 1.0, alpha: 0.55)
        self.statusLabel.numberOfLines = 0
        self.statusLabel.textAlignment = .left
        self.view.addSubview(self.statusLabel)

        self.queueTable.backgroundColor = .clear
        self.queueTable.separatorStyle = .none
        self.queueTable.showsVerticalScrollIndicator = false
        self.queueTable.rowHeight = 64.0
        self.queueTable.dataSource = self
        self.queueTable.delegate = self
        self.queueTable.register(UITableViewCell.self, forCellReuseIdentifier: "q")
        self.queueTable.isHidden = true
        self.view.addSubview(self.queueTable)

        self.progressSlider.addTarget(self, action: #selector(self.scrubBegan), for: .touchDown)
        self.progressSlider.addTarget(self, action: #selector(self.scrubEnded), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        self.progressSlider.addTarget(self, action: #selector(self.scrubChanged), for: .valueChanged)
        self.view.addSubview(self.progressSlider)
        self.spectrum.isUserInteractionEnabled = false
        self.spectrum.isHidden = !UserDefaults.standard.bool(forKey:"vg.spectrum")
        self.view.addSubview(self.spectrum)
        for label in [self.elapsedLabel, self.remainingLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 12.0, weight: .medium)
            label.textColor = UIColor(white: 1.0, alpha: 0.55)
            self.view.addSubview(label)
        }
        self.remainingLabel.textAlignment = .right

        self.symbolButton(self.previousButton, "backward.fill", size: 25.0)
        self.symbolButton(self.playButton, "pause.fill", size: 36.0)
        self.symbolButton(self.nextButton, "forward.fill", size: 25.0)
        self.previousButton.addTarget(self, action: #selector(self.previousPressed), for: .touchUpInside)
        let previousHold = UILongPressGestureRecognizer(target: self, action: #selector(self.skimHeld(_:)))
        previousHold.minimumPressDuration = 0.4
        self.previousButton.addGestureRecognizer(previousHold)
        let nextHold = UILongPressGestureRecognizer(target: self, action: #selector(self.skimHeld(_:)))
        nextHold.minimumPressDuration = 0.4
        self.nextButton.addGestureRecognizer(nextHold)
        self.losslessLabel.text = "Lossless"
        self.losslessLabel.font = UIFont.systemFont(ofSize: 11.0, weight: .semibold)
        self.losslessLabel.textColor = UIColor(white: 1.0, alpha: 0.75)
        self.losslessLabel.textAlignment = .center
        self.losslessLabel.layer.borderColor = UIColor(white: 1.0, alpha: 0.5).cgColor
        self.losslessLabel.layer.borderWidth = 1.0
        self.losslessLabel.layer.cornerRadius = 4.0
        self.losslessLabel.isHidden = true
        self.view.addSubview(self.losslessLabel)
        self.playButton.addTarget(self, action: #selector(self.playPressed), for: .touchUpInside)
        self.nextButton.addTarget(self, action: #selector(self.nextPressed), for: .touchUpInside)
        self.shuffleButton.addTarget(self, action: #selector(self.toggleShuffle), for: .touchUpInside)
        self.repeatButton.addTarget(self, action: #selector(self.cycleRepeat), for: .touchUpInside)
        self.view.addSubview(self.shuffleButton)
        self.view.addSubview(self.repeatButton)
        self.updatePlaybackModes()
        self.view.addSubview(self.previousButton)
        self.view.addSubview(self.playButton)
        self.view.addSubview(self.nextButton)

        self.volumeView.tintColor = .white
        // MARK: VGRAM — the volume is a thin bar without a knob, like Apple Music (item 223)
        self.volumeView.setVolumeThumbImage(UIGraphicsImageRenderer(size: CGSize(width: 2.0, height: 14.0)).image { _ in }, for: .normal)
        self.volumeView.setMinimumVolumeSliderImage(vgTrackImage(UIColor(white: 1.0, alpha: 0.85)), for: .normal)
        self.volumeView.setMaximumVolumeSliderImage(vgTrackImage(UIColor(white: 1.0, alpha: 0.25)), for: .normal)
        self.view.addSubview(self.volumeView)
        self.volumeLow.image = UIImage(systemName: "speaker.fill")
        self.volumeHigh.image = UIImage(systemName: "speaker.wave.3.fill")
        for icon in [self.volumeLow, self.volumeHigh] {
            icon.tintColor = UIColor(white: 1.0, alpha: 0.55)
            icon.contentMode = .scaleAspectFit
            self.view.addSubview(icon)
        }

        self.symbolButton(self.lyricsButton, "quote.bubble.fill", size: 20.0)
        self.lyricsButton.layer.cornerRadius = 18.0
        self.lyricsButton.addTarget(self, action: #selector(self.lyricsPressed), for: .touchUpInside)
        self.routeButton.tintColor = UIColor(white: 1.0, alpha: 0.8)
        self.routeButton.activeTintColor = .white
        self.symbolButton(self.queueButton, "list.bullet", size: 20.0)
        self.queueButton.addTarget(self, action: #selector(self.queuePressed), for: .touchUpInside)
        self.view.addSubview(self.lyricsButton)
        self.view.addSubview(self.routeButton)
        self.view.addSubview(self.queueButton)

        // MARK: VGRAM — karaoke: takes the singer's voice down while the lyrics run (item 196)
        self.symbolButton(self.karaokeButton, "music.mic", size: 18.0)
        self.karaokeButton.layer.cornerRadius = 20.0
        self.karaokeButton.backgroundColor = UIColor(white: 1.0, alpha: 0.18)
        self.karaokeButton.addTarget(self, action: #selector(self.karaokePressed), for: .touchUpInside)
        self.view.addSubview(self.karaokeButton)
        self.configureFocusButton()
        self.focusButton.backgroundColor = UIColor(white: 1, alpha: 0.16)
        self.focusButton.layer.cornerRadius = 20
        self.focusButton.addTarget(self, action: #selector(self.toggleLyricsOnly), for: .touchUpInside)
        self.view.addSubview(self.focusButton)
        self.updateKaraokeButton()

        // MARK: VGRAM — vibration to the beat switched right in the player, like Music Haptics (item 201)
        self.hapticsButton.titleLabel?.font = .systemFont(ofSize: 13.0, weight: .semibold)
        self.hapticsButton.layer.cornerRadius = 6.0
        self.hapticsButton.addTarget(self, action: #selector(self.hapticsPressed), for: .touchUpInside)
        self.view.addSubview(self.hapticsButton)
        self.updateHapticsButton()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(self.panned(_:)))
        pan.delegate = self
        self.view.addGestureRecognizer(pan)
        self.grabber.isUserInteractionEnabled = true
        self.grabber.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.closePressed)))

        self.updateMoreMenu()
        self.updateLyricsMode(animated: false)

        self.stateDisposable = (self.context.sharedContext.mediaManager.globalMediaPlayerState
        |> deliverOnMainQueue).start(next: { [weak self] value in
            guard let self else {
                return
            }
            guard let value, case let .state(state) = value.1 else {
                return
            }
            self.status = state.status
            if state.order != self.playOrder || state.looping != self.playLooping {
                self.playOrder = state.order
                self.playLooping = state.looping
                self.updatePlaybackModes()
                self.queueLoadedFor = nil
                if self.queueMode { self.loadQueue() }
                self.updateMoreMenu()
            }
            let location = state.playlistLocation as? PeerMessagesPlaylistLocation
            let messageId = (state.item as? MessageMediaPlaylistItem)?.message.id
            self.currentMessage = (state.item as? MessageMediaPlaylistItem)?.message
            let vgMime = (self.currentMessage?.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile)?.mimeType.lowercased() ?? ""
            let vgFileName = ((self.currentMessage?.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile)?.fileName ?? "").lowercased()
            self.losslessLabel.isHidden = !(vgMime.contains("flac") || vgFileName.hasSuffix(".flac") || vgMime.contains("alac") || vgFileName.hasSuffix(".alac"))
            let locationChanged = location?.playlistId != self.playlistLocation?.playlistId
            self.playlistLocation = location
            if messageId != self.currentMessageId {
                self.currentMessageId = messageId
                self.updateMoreMenu()
                self.updateStar()
                self.updateDownloadButton()
                if self.queueMode {
                    self.queueTable.reloadData()
                    self.scrollQueueToCurrent(animated: true)
                }
            }
            if locationChanged {
                self.queueLoadedFor = nil
                if self.queueMode {
                    self.loadQueue()
                }
            }
            var title = ""
            var artist = ""
            var albumArt: SharedMediaPlaybackAlbumArt?
            if case let .music(titleValue, performer, albumArtValue, _, _) = state.item.displayData {
                title = titleValue ?? ""
                artist = performer ?? ""
                albumArt = albumArtValue
            }
            var fileReference: FileMediaReference?
            if case let .telegramFile(reference, _, _) = state.item.playbackData?.source {
                fileReference = reference
            }
            // MARK: VGRAM — the name Shazam heard, for a song whose tags are only a file name (item 228)
            var shownTitle = title
            var shownArtist = artist
            if let fileId = fileReference?.media.fileId.id, let match = VGShazamCache.match(fileId: fileId), title.isEmpty || artist.isEmpty || vgLooksLikeFileName(title) {
                shownTitle = match.title
                if !match.artist.isEmpty {
                    shownArtist = match.artist
                }
            }
            // MARK: VGRAM — item 265: the name and performer the user set for this song come first, and its lyrics are
            // looked for by them
            var searchTitle = title
            var searchArtist = artist
            if let fileId = fileReference?.media.fileId.id, let tag = VGSongTags.get(fileId: fileId) {
                if !tag.title.isEmpty {
                    shownTitle = tag.title
                    searchTitle = tag.title
                }
                if !tag.artist.isEmpty {
                    shownArtist = tag.artist
                    searchArtist = tag.artist
                }
            }
            self.titleLabel.text = shownTitle.isEmpty ? (self.ru ? "Без названия" : "Untitled") : shownTitle
            self.currentFileReference = fileReference
            let key = self.trackKey(title: searchTitle, artist: searchArtist)
            if !self.recognizedLyrics || self.loadedKey != key {
                self.artistLabel.text = shownArtist
            }
            self.updateStar()
            if key != self.loadedKey {
                self.loadedKey = key
                self.spectralSubscription.set(nil)
                self.spectrum.values = []
                if UserDefaults.standard.bool(forKey:"vg.spectrum") {
                    let events = self.context.sharedContext.mediaManager.filteredMusicPlayerAudioFeatures(accountId:self.context.account.id, playlistId:state.playlistId, itemId:state.item.id)
                    self.spectralSubscription.set((events |> deliverOnMainQueue).start(next: { [weak self] frames in
                        guard let self, let frame = frames.last else { return }
                        self.spectrum.push(bass:frame.bassDB, level:frame.levelDB, flux:frame.flux)
                    }))
                }
                self.loadBeats(fileReference: fileReference, key: key)
                self.loadArt(fileReference: fileReference, albumArt: albumArt, seed: key)
                self.loadLyrics(title: searchTitle, artist: searchArtist, duration: state.status.duration)
            }
            self.lastAlbumArt = albumArt
            self.updatePlayButton()
        })
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.startPaletteCycle()
        NotificationCenter.default.addObserver(self, selector: #selector(self.motionPreferenceChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        if self.displayLink == nil {
            let link = CADisplayLink(target: VGPlayerLinkTarget(self), selector: #selector(VGPlayerLinkTarget.step))
            link.preferredFramesPerSecond = 30
            link.add(to: .main, forMode: .common)
            self.displayLink = link
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.displayLink?.invalidate()
        self.displayLink = nil
        self.paletteTimer?.invalidate()
        self.paletteTimer = nil
        NotificationCenter.default.removeObserver(self, name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    // MARK: VGRAM — item 319: the small line under a lyrics line: backing vocals, then the translation
    private func updateSubLabels() {
        for (index, _) in self.lineLabels.enumerated() {
            let backing = self.backingTexts[index]
            let translation = self.showsTranslation ? self.translatedTexts[index] : nil
            if backing == nil && (translation == nil || translation?.isEmpty == true) {
                self.subLabels[index]?.removeFromSuperview()
                self.subLabels[index] = nil
                continue
            }
            let label: UILabel
            if let current = self.subLabels[index] {
                label = current
            } else {
                label = UILabel()
                label.numberOfLines = 0
                label.isUserInteractionEnabled = false
                self.lyricsScroll.addSubview(label)
                self.subLabels[index] = label
            }
            let text = NSMutableAttributedString()
            if let backing {
                text.append(NSAttributedString(string: backing, attributes: [.font: UIFont.systemFont(ofSize: 20.0, weight: .semibold), .foregroundColor: UIColor(white: 1.0, alpha: 0.55)]))
            }
            if let translation, !translation.isEmpty {
                if text.length > 0 {
                    text.append(NSAttributedString(string: "\n"))
                }
                text.append(NSAttributedString(string: translation, attributes: [.font: UIFont.italicSystemFont(ofSize: 19.0), .foregroundColor: UIColor(white: 1.0, alpha: 0.7)]))
            }
            label.attributedText = text
        }
        self.layoutLines()
    }

    private func toggleTranslation() {
        if self.showsTranslation {
            self.showsTranslation = false
            self.updateSubLabels()
            self.updateMoreMenu()
            return
        }
        self.showsTranslation = true
        self.updateMoreMenu()
        if self.translatedTexts.count == self.lines.count && !self.translatedTexts.isEmpty {
            self.updateSubLabels()
            return
        }
        self.requestTranslation()
    }

    private func requestTranslation() {
        guard !self.lines.isEmpty else {
            return
        }
        let toLang = UserDefaults.standard.string(forKey: "vadogram.lyricsTranslateLang") ?? self.context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
        let texts = self.lines.enumerated().map { index, line -> (String, [MessageTextEntity]) in
            let main = self.mainTexts[index] ?? line.text
            return (main == "•••" ? "" : main, [])
        }
        let lineCount = self.lines.count
        self.translationDisposable?.dispose()
        self.translationDisposable = (self.context.engine.messages.translate(texts: texts, toLang: toLang)
        |> deliverOnMainQueue).start(next: { [weak self] result in
            guard let self, self.lines.count == lineCount else {
                return
            }
            var translated: [Int: String] = [:]
            for (index, item) in result.enumerated() where index < lineCount {
                let original = texts[index].0
                // A line already in this language comes back the same: no need to show it twice
                if !item.0.isEmpty && item.0.lowercased() != original.lowercased() {
                    translated[index] = item.0
                } else {
                    translated[index] = ""
                }
            }
            self.translatedTexts = translated
            self.updateSubLabels()
        }, error: { [weak self] _ in
            guard let self else {
                return
            }
            self.showsTranslation = false
            self.updateMoreMenu()
        })
    }

    private func thumbImage(side: CGFloat) -> UIImage? {
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 0.0, y: 0.0, width: side, height: side))
        }
    }

    // MARK: Layout
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        let safe = self.view.safeAreaInsets
        self.backgroundImageView.bounds = bounds
        self.backgroundImageView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        self.backgroundBlur.frame = bounds
        self.tintLayer.frame = bounds
        // The volume slider's own AirPlay button is hidden: AirPlay has its own button at the bottom
        for subview in self.volumeView.subviews where subview is UIButton {
            subview.isHidden = true
        }
        if self.blobsView.frame != bounds {
            self.blobsView.frame = bounds
            self.layoutBlobs()
        }
        let landscape = bounds.width > bounds.height
        self.grabber.frame = CGRect(x: (bounds.width - 40.0) / 2.0, y: max(safe.top, 8.0) + 4.0, width: 40.0, height: 5.0)

        let side: CGFloat = 24.0
        let usableWidth = bounds.width - safe.left - safe.right
        let splitX = safe.left + floor(usableWidth * 0.48)
        let railX = safe.left + 2
        let columnStart = railX + 46
        let contentWidth = landscape ? min(400, splitX - columnStart - 20) : bounds.width - side * 2
        let contentLeft = landscape ? columnStart + (splitX - columnStart - contentWidth) * 0.5 : side
        self.titleLabel.textAlignment = landscape ? .center : .left
        self.artistLabel.textAlignment = landscape ? .center : .left
        self.titleLabel.font = .systemFont(ofSize: landscape ? 15 : 17, weight: .semibold)
        self.artistLabel.font = .systemFont(ofSize: landscape ? 13 : 15)
        self.bigCover.layer.cornerRadius = landscape ? 8 : 14

        // Controls, from the bottom up
        let bottom = bounds.height - max(safe.bottom, 16.0)
        let controls: [UIView] = [self.shuffleButton, self.lyricsButton, self.routeButton, self.queueButton, self.repeatButton]
        let spacing = contentWidth / CGFloat(controls.count)
        for (index, button) in controls.enumerated() {
            let x = contentLeft + contentWidth / 2.0 + (CGFloat(index) - 2.0) * spacing
            button.frame = CGRect(x: x - 22.0, y: bottom - 44.0, width: 44.0, height: 44.0)
        }
        let volumeY = bottom - 44.0 - (landscape ? 24.0 : 44.0)
        self.volumeLow.frame = CGRect(x: contentLeft, y: volumeY + 4.0, width: 14.0, height: 14.0)
        self.volumeHigh.frame = CGRect(x: contentLeft + contentWidth - 20.0, y: volumeY + 3.0, width: 20.0, height: 16.0)
        self.volumeView.frame = CGRect(x: contentLeft + 26.0, y: volumeY, width: contentWidth - 56.0, height: 24.0)
        let transportY = volumeY - (landscape ? 48.0 : 86.0)
        let transportHeight: CGFloat = landscape ? 48 : 64
        let center = contentLeft + contentWidth / 2.0
        self.playButton.frame = CGRect(x: center - 36.0, y: transportY, width: 72.0, height: transportHeight)
        self.previousButton.frame = CGRect(x: center - contentWidth * 0.3 - 32.0, y: transportY, width: 64.0, height: transportHeight)
        self.nextButton.frame = CGRect(x: center + contentWidth * 0.3 - 32.0, y: transportY, width: 64.0, height: transportHeight)
        let progressY = transportY - (landscape ? 42.0 : 56.0)
        self.progressSlider.frame = CGRect(x: contentLeft, y: progressY, width: contentWidth, height: 24.0)
        self.elapsedLabel.frame = CGRect(x: contentLeft, y: progressY + 24.0, width: 80.0, height: 16.0)
        self.remainingLabel.frame = CGRect(x: contentLeft + contentWidth - 80.0, y: progressY + 24.0, width: 80.0, height: 16.0)
        self.losslessLabel.frame = CGRect(x: contentLeft + (contentWidth - 66.0) / 2.0, y: progressY + 25.0, width: 66.0, height: 16.0)
        let hapticsSize = self.hapticsButton.sizeThatFits(CGSize(width: contentWidth - 170.0, height: 26.0))
        let hapticsWidth = max(44, min(contentWidth - 170.0, hapticsSize.width + 20.0))
        self.hapticsButton.frame = CGRect(x: contentLeft + (contentWidth - hapticsWidth) / 2.0, y: progressY + 20.0, width: hapticsWidth, height: 24.0)

        // Header with the small cover
        let headerY = self.grabber.frame.maxY + (landscape ? 10.0 : 22.0)
        let showSmall = landscape ? false : (self.lyricsMode || self.queueMode)
        let coverTop = headerY
        if landscape {
            // Keep the artwork, titles and transport on one axis. The side
            // buttons never consume the title's width, even on a small phone.
            let top = safe.top + 10
            let available = max(40, progressY - top - 44)
            let coverSide = min(contentWidth, available)
            let coverY = top + floor((available - coverSide) * 0.5)
            self.bigCover.frame = CGRect(x: center - coverSide / 2, y: coverY, width: coverSide, height: coverSide)
            let titleY = progressY - 40
            self.titleLabel.frame = CGRect(x: contentLeft, y: titleY, width: contentWidth, height: 20)
            self.artistLabel.frame = CGRect(x: contentLeft, y: titleY + 20, width: contentWidth, height: 18)
            let rail = [self.starButton, self.downloadButton, self.karaokeButton, self.moreButton]
            let railTop = max(top, (bottom + top - 176) / 2)
            for (i, button) in rail.enumerated() {
                button.frame = CGRect(x: railX, y: railTop + CGFloat(i) * 44, width: 40, height: 40)
            }
            self.lyricsScroll.frame = CGRect(x: splitX, y: safe.top, width: bounds.width - safe.right - splitX, height: bottom - safe.top)
        } else if showSmall {
            self.smallCover.frame = CGRect(x: contentLeft, y: coverTop, width: 60.0, height: 60.0)
            let textX = contentLeft + 72.0
            self.titleLabel.frame = CGRect(x: textX, y: coverTop + 10.0, width: contentWidth - 72.0 - 124.0, height: 22.0)
            self.artistLabel.frame = CGRect(x: textX, y: coverTop + 32.0, width: contentWidth - 72.0 - 124.0, height: 20.0)
            self.starButton.frame = CGRect(x: contentLeft + contentWidth - 80.0, y: coverTop + 12.0, width: 36.0, height: 36.0)
            self.moreButton.frame = CGRect(x: contentLeft + contentWidth - 36.0, y: coverTop + 12.0, width: 36.0, height: 36.0)
            self.downloadButton.frame = self.starButton.frame.offsetBy(dx: -44.0, dy: 0.0)
            let lyricsTop = coverTop + 76.0
            self.lyricsScroll.frame = CGRect(x: 0.0, y: lyricsTop, width: bounds.width, height: progressY - lyricsTop - 12.0)
        } else {
            let titleY = progressY - 66.0
            let available = titleY - headerY - 20.0
            let coverSide = max(80.0, min(contentWidth, available))
            self.bigCover.frame = CGRect(x: contentLeft + (contentWidth - coverSide) / 2.0, y: headerY + (available - coverSide) / 2.0, width: coverSide, height: coverSide)
            self.titleLabel.frame = CGRect(x: contentLeft, y: titleY, width: contentWidth - 124.0, height: 24.0)
            self.artistLabel.frame = CGRect(x: contentLeft, y: titleY + 24.0, width: contentWidth - 124.0, height: 20.0)
            self.starButton.frame = CGRect(x: contentLeft + contentWidth - 80.0, y: titleY + 4.0, width: 36.0, height: 36.0)
            self.moreButton.frame = CGRect(x: contentLeft + contentWidth - 36.0, y: titleY + 4.0, width: 36.0, height: 36.0)
            self.downloadButton.frame = self.starButton.frame.offsetBy(dx: -44.0, dy: 0.0)
            self.lyricsScroll.frame = CGRect(x: 0.0, y: headerY, width: bounds.width, height: 0.0)
        }
        self.smallCover.isHidden = !showSmall
        self.bigCover.isHidden = !landscape && showSmall
        self.lyricsScroll.isHidden = self.queueMode || !(landscape || self.lyricsMode)
        self.queueTable.frame = self.lyricsScroll.frame.width > 0.0 && self.lyricsScroll.frame.height > 0.0 ? self.lyricsScroll.frame : CGRect(x: 0.0, y: headerY, width: bounds.width, height: 0.0)
        self.queueTable.isHidden = !self.queueMode
        if !landscape {
            self.karaokeButton.frame = CGRect(x: contentLeft + contentWidth - 40.0, y: progressY - 52.0, width: 40.0, height: 40.0)
        }
        self.karaokeButton.isHidden = !(self.lyricsMode || landscape) || self.queueMode || self.lines.isEmpty
        self.focusButton.isHidden = !self.lyricsOnly && self.karaokeButton.isHidden
        if self.lyricsOnly {
            self.lyricsScroll.isHidden = false
            self.lyricsScroll.frame = CGRect(x: safe.left, y: safe.top, width: usableWidth, height: bottom - safe.top)
        }
        if self.lyricsOnly || landscape {
            self.focusButton.frame = CGRect(x: bounds.width - safe.right - 52, y: safe.top + 6, width: 40, height: 40)
        } else {
            self.focusButton.frame = self.karaokeButton.frame.offsetBy(dx: -50, dy: 0)
        }
        self.statusLabel.frame = CGRect(x: self.lyricsScroll.frame.minX + side, y: self.lyricsScroll.frame.minY + 20.0, width: max(0.0, self.lyricsScroll.frame.width - side * 2.0), height: 60.0)
        self.statusLabel.isHidden = self.lyricsScroll.isHidden || self.statusLabel.text == nil
        self.updateLyricFade()
        self.spectrum.frame = CGRect(x:self.progressSlider.frame.midX-44,y:self.progressSlider.frame.maxY-2,width:88,height:14)
        self.decoratePlayer()
        if self.vgLyricsViewport != self.lyricsScroll.bounds.size {
            self.vgLyricsViewport = self.lyricsScroll.bounds.size
            self.followLine = true
        }
        self.layoutLines()
    }

    // MARK: Cover and background
    private var accountId: Int64 {
        return self.context.account.peerId.toInt64()
    }

    private var currentFileId: Int64? {
        return self.currentFileReference?.media.fileId.id
    }

    private func trackKey(title: String, artist: String) -> String {
        return "\(self.currentFileId ?? 0)|\(title.utf8.count):\(title)|\(artist)"
    }

    private func loadArt(fileReference: FileMediaReference?, albumArt: SharedMediaPlaybackAlbumArt?, seed: String) {
        self.artDisposable?.dispose()
        // MARK: VGRAM — a cover the user picked comes first, then the one saved with a download (works offline)
        let fileId = fileReference?.media.fileId.id
        if let fileId, let custom = VGCustomCovers.cover(fileId: fileId, self.accountId) {
            self.applyArt(custom, seed: seed)
            return
        }
        self.applyArt(fileId.flatMap { VGDownloads.cover(fileId: $0, self.accountId) }, seed: seed)
        guard fileReference != nil || albumArt != nil else {
            return
        }
        self.artDisposable = (playerAlbumArt(engine: self.context.engine, fileReference: fileReference, albumArt: albumArt, thumbnail: false, drawPlaceholderWhenEmpty: false)
        |> map { generator -> UIImage? in
            let size = CGSize(width: 600.0, height: 600.0)
            return generator(TransformImageArguments(corners: ImageCorners(), imageSize: size, boundingSize: size, intrinsicInsets: .zero))?.generateImage()
        }
        |> deliverOnMainQueue).start(next: { [weak self] image in
            guard let self, let image, self.loadedKey == seed else {
                return
            }
            if let fileId {
                VGDownloads.saveCover(image, fileId: fileId, self.accountId)
            }
            self.applyArt(image, seed: seed)
        })
    }

    private func applyArt(_ image: UIImage?, seed: String) {
        self.coverImage = image
        self.view.setNeedsLayout()
        self.smallCover.image = image
        self.bigCover.image = image
        // MARK: VGRAM — the cover behind is blurred once here, as a tiny picture stretched soft (item 218), instead
        // of a live blur that worked every frame
        if image == nil {
            let accent = self.context.sharedContext.currentPresentationData.with { $0.theme.list.itemAccentColor }
            self.backgroundImageView.image = nil
            self.view.backgroundColor = UIColor(white: 0.05, alpha: 1)
            self.applyPalette([CGFloat(0.53), 0.76, 0.65, 0.87].map { accent.mixedWith(.black, alpha: $0) })
        } else if VGQuartz.enabled {
            self.backgroundImageView.image = nil
            self.view.backgroundColor = UIColor(white: 0.045, alpha: 1)
            let tint = VGQuartz.tint(VGQuartz.color, dark:true)
            var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            tint.getHue(&h, saturation:&sat, brightness:&b, alpha:&a)
            let shades: [CGFloat] = [0.67, 0.24, 0.47, 0.84]
            self.applyPalette(shades.map { UIColor(hue:h, saturation:sat, brightness:$0, alpha:1) })
        } else {
            self.backgroundImageView.image = image.flatMap(vgSoftBackdrop)
            // Fallback palette for covers without enough distinct samples.
            var hash: UInt32 = 5381
            for scalar in seed.unicodeScalars {
                hash = (hash &* 33) &+ scalar.value
            }
            let hue = CGFloat(hash % 360) / 360.0
            let first = image.flatMap { vgAverageColor($0, rect: CGRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5)) } ?? UIColor(hue: hue, saturation: 0.55, brightness: 0.55, alpha: 1.0)
            let second = image.flatMap { vgAverageColor($0, rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)) } ?? UIColor(hue: (hue + 0.18).truncatingRemainder(dividingBy: 1.0), saturation: 0.6, brightness: 0.35, alpha: 1.0)
            self.view.backgroundColor = vgVivid(second, brightness: 0.2).withAlphaComponent(1.0)
            var palette = image.flatMap { vgCoverPalette($0) } ?? []
            if palette.count < 4 {
                palette = [vgVivid(first), vgVivid(second), UIColor(hue: (hue + 0.5).truncatingRemainder(dividingBy: 1.0), saturation: 0.5, brightness: 0.5, alpha: 1.0), vgVivid(first, brightness: 0.3)]
            }
            self.applyPalette(palette)
        }
        if image == nil {
            let accent = self.context.sharedContext.currentPresentationData.with { $0.theme.list.itemAccentColor }
            let ink = accent.mixedWith(.white, alpha: 0.35)
            self.bigCover.image = vgMusicNote(320, accent: ink)
            self.bigCover.contentMode = .scaleAspectFit
            self.smallCover.image = vgMusicNote(64, accent: ink)
            self.smallCover.contentMode = .scaleAspectFit
        } else {
            self.bigCover.contentMode = .scaleAspectFill
            self.smallCover.contentMode = .scaleAspectFill
        }
    }

    // MARK: Living background
    private func applyPalette(_ palette: [UIColor]) {
        self.currentPalette = palette
        self.paletteShift = 0
        self.applyPaletteColors(palette, duration: 1.2)
    }

    /// MARK: VGRAM — item 319: the cover's colours slowly move from one spot to another, so the background shimmers
    /// like Apple Music's
    @objc private func motionPreferenceChanged() {
        self.blobsView.layer.removeAnimation(forKey: "pulse")
        self.tintLayer.removeAnimation(forKey:"vgPulse")
        if !UIAccessibility.isReduceMotionEnabled, self.beats.isEmpty, let key = self.loadedKey {
            self.loadBeats(fileReference:self.currentFileReference, key:key)
        }
        self.layoutBlobs()
        self.startPaletteCycle()
        self.applyPaletteColors(self.currentPalette, duration: 0.4)
    }

    private func startPaletteCycle() {
        self.paletteTimer?.invalidate()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let timer = Foundation.Timer(timeInterval: 6.0, repeats: true, block: { [weak self] _ in
            guard let self, self.currentPalette.count > 1 else {
                return
            }
            self.paletteShift += 1
            let count = self.currentPalette.count
            let rotated = (0 ..< count).map { self.currentPalette[($0 + self.paletteShift) % count] }
            self.applyPaletteColors(rotated, duration: 5.5)
        })
        RunLoop.main.add(timer, forMode: .common)
        self.paletteTimer = timer
    }

    private func applyPaletteColors(_ palette: [UIColor], duration: Double) {
        guard !palette.isEmpty else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let style = VGQuartz.enabled ? nil : UserDefaults.standard.string(forKey: "vg.player")
        let motion = !UIAccessibility.isReduceMotionEnabled
        for (i, blob) in self.blobLayers.enumerated() {
            let color: UIColor
            let slot = (i + self.paletteShift) % 4
            if style == "ink" {
                color = UIColor(white: [CGFloat(0.13), 0.36, 0.19, 0.29][slot], alpha: 1)
            } else if style == "violet" {
                let hues: [CGFloat] = [0.74, 0.55, 0.68, 0.80]
                color = UIColor(hue: hues[slot], saturation: 0.69, brightness: 0.78, alpha: 1)
            } else {
                // Even monochrome artwork should have distinct pools of light.
                let source = palette[i % palette.count]
                var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                if source.getHue(&h, saturation: &s, brightness: &b, alpha: &a) {
                    let levels: [CGFloat] = [0.60, 1.04, 0.76, 0.95]
                    color = UIColor(hue: h, saturation: s, brightness: min(0.82, b * levels[slot]), alpha: 1)
                } else {
                    color = source
                }
            }
            let colors = [color.withAlphaComponent(0.95).cgColor, color.withAlphaComponent(0.55).cgColor, color.withAlphaComponent(0.0).cgColor]
            if motion, let previous = blob.presentation()?.colors ?? blob.colors {
                let fade = CABasicAnimation(keyPath: "colors")
                fade.fromValue = previous
                fade.toValue = colors
                fade.duration = duration
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                blob.add(fade, forKey: "colors")
            } else {
                blob.removeAnimation(forKey: "colors")
            }
            blob.colors = colors
            blob.locations = [0.0, 0.45, 1.0]
        }
        CATransaction.commit()
    }

    private func layoutBlobs() {
        let bounds = self.blobsView.bounds
        guard bounds.width > 0.0 else {
            return
        }
        let side = max(bounds.width, bounds.height) * 1.14
        let anchors: [CGPoint] = [CGPoint(x: 0.15, y: 0.15), CGPoint(x: 0.9, y: 0.25), CGPoint(x: 0.2, y: 0.8), CGPoint(x: 0.85, y: 0.9), CGPoint(x: 0.5, y: 0.5)]
        for (i, blob) in self.blobLayers.enumerated() {
            let anchor = anchors[i % anchors.count]
            blob.bounds = CGRect(x: 0.0, y: 0.0, width: side, height: side)
            blob.position = CGPoint(x: anchor.x * bounds.width, y: anchor.y * bounds.height)
            blob.removeAnimation(forKey: "drift")
            guard !UIAccessibility.isReduceMotionEnabled else { continue }
            let drift = CAKeyframeAnimation(keyPath: "position")
            let radius = side * 0.24
            var points: [NSValue] = []
            for step in 0 ... 4 {
                let angle = Double(step) / 4.0 * Double.pi * 2.0 + Double(i) * 1.3
                points.append(NSValue(cgPoint: CGPoint(x: blob.position.x + CGFloat(cos(angle)) * radius, y: blob.position.y + CGFloat(sin(angle * (i % 2 == 0 ? 1.0 : -1.0))) * radius)))
            }
            drift.values = points
            drift.calculationMode = .cubicPaced
            drift.duration = 13.0 + Double(i) * 2.3
            drift.repeatCount = .infinity
            drift.isRemovedOnCompletion = false
            blob.add(drift, forKey: "drift")
        }
    }

    private func pulseBackground(strength: Double) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let scale = 1.0 + 0.058 * CGFloat(strength)
        self.blobsView.layer.removeAnimation(forKey: "pulse")
        let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
        pulse.values = [1.0, scale, 1.0]
        pulse.keyTimes = [0.0, 0.18, 1.0]
        pulse.duration = 0.35
        self.blobsView.layer.add(pulse, forKey: "pulse")
        let glimmer = CABasicAnimation(keyPath:"opacity")
        glimmer.fromValue = 1 - strength * 0.22
        glimmer.toValue = 1
        glimmer.duration = 0.33
        self.tintLayer.add(glimmer, forKey:"vgPulse")
        if !lyricsScroll.isHidden, lineLabels.indices.contains(currentIndex) {
            let light = CABasicAnimation(keyPath:"shadowOpacity")
            light.fromValue = 0.50 + strength * 0.4
            light.toValue = 0.32
            light.duration = 0.31
            light.timingFunction = CAMediaTimingFunction(name:.easeOut)
            lineLabels[currentIndex].layer.add(light, forKey:"vgBeat")
        }
    }

    // MARK: Beat
    private func loadBeats(fileReference: FileMediaReference?, key: String) {
        self.beatDisposable?.dispose()
        self.lastHapticTime = -1
        self.beatDisposable = nil
        self.beats = []
        self.beatsKey = key
        guard let fileReference, VadoGramSettings.musicBeatHaptics || !UIAccessibility.isReduceMotionEnabled else {
            return
        }
        if let saved = VGDownloads.beats(fileId: fileReference.media.fileId.id, self.accountId), !saved.isEmpty {
            self.beats = saved
            if VadoGramSettings.musicBeatHaptics && self.haptic == nil {
                self.haptic = UIImpactFeedbackGenerator(style: .medium)
            }
            self.haptic?.prepare()
            return
        }
        self.beatDisposable = vgSongFilePath(context: self.context, fileReference: fileReference, completion: { [weak self] path in
            DispatchQueue.global(qos: .utility).async {
                let beats = vgDetectBeats(path: path)
                DispatchQueue.main.async {
                    guard let self, self.beatsKey == key else {
                        return
                    }
                    self.beats = beats
                    if VadoGramSettings.musicBeatHaptics && self.haptic == nil {
                        self.haptic = UIImpactFeedbackGenerator(style: .medium)
                    }
                    self.haptic?.prepare()
                }
            }
        })
    }

    private func checkBeat(time: Double) {
        guard !self.beats.isEmpty, !self.isScrubbing, let status = self.status, case .playing = status.status else {
            self.lastHapticTime = time
            return
        }
        let previous = self.lastHapticTime
        self.lastHapticTime = time
        // A seek or a pause jumps the time: no burst of taps then
        guard time > previous, time - previous < 0.3 else {
            return
        }
        var low = 0
        var high = self.beats.count
        while low < high {
            let mid = (low + high) / 2
            if self.beats[mid].time <= previous {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low < self.beats.count, self.beats[low].time <= time {
            let beat = self.beats[low]
            if VadoGramSettings.musicBeatHaptics {
                self.haptic?.impactOccurred(intensity: CGFloat(0.45 + 0.55 * beat.strength))
                self.haptic?.prepare()
            }
            self.pulseBackground(strength: beat.strength)
        }
    }

    // MARK: Lyrics
    private func loadLyrics(title: String, artist: String, duration: Double, useSaved: Bool = true) {
        self.alignCancel?()
        self.alignCancel = nil
        self.timingGeneration += 1
        self.songTitle = title
        self.songArtist = artist
        self.userScrolledAt = 0.0
        self.lyricsScroll.setContentOffset(.zero, animated: false)
        self.setLyricsOnly(false)
        self.lines = []
        if let fileId = self.currentFileId { VGRAMLiveLyricsRuntime.shared.prepared(accountId: self.accountId, fileId: fileId, lines: []) }
        self.recognitionDisposable?.dispose()
        self.recognitionDisposable = nil
        self.recognizedLyrics = false
        self.rebuildLines()
        let key = self.trackKey(title: title, artist: artist)
        // MARK: VGRAM — the user's own words for this song come before everything (item 220)
        if let fileId = self.currentFileId, let own = VGUserLyrics.load(fileId: fileId), !own.isEmpty {
            self.recognizedLyrics = false
            self.showLyrics(own)
            return
        }
        // A successful lookup is authoritative until the user explicitly refreshes it.
        // Skip remote enrichment and automatic realignment on a cache hit.
        if useSaved, let fileId = self.currentFileId, let saved = VGDownloads.lyrics(fileId: fileId, self.accountId), !saved.isEmpty {
            self.showLyrics(saved, fromTiming: true)
            return
        }
        // MARK: VGRAM — the built-in Shazam (item 228): the song's own sound tells its real name first, so a file
        // called "New Recording 4" or a long id gets the right lyrics (and the wrong song's words aren't picked)
        if let fileReference = self.currentFileReference, let fileId = self.currentFileId, VGSongTags.get(fileId: fileId) == nil {
            if case let .some(cached) = VGShazamCache.load(fileId: fileId) {
                // MARK: VGRAM — item 274: a match in another writing system than the file's own name (a Chinese song
                // for «Роман — Винтаж») is a wrong guess; the file's name is used instead
                var useMatch = cached != nil
                if let cached, vgScriptKind(title + " " + artist).cjk == 0, vgScriptKind(title + artist).letters > 0, vgScriptKind(cached.title + " " + cached.artist).cjk > 0 {
                    useMatch = false
                }
                self.vgFindLyrics(title: useMatch ? (cached?.title ?? title) : title, artist: useMatch ? (cached.flatMap { $0.artist.isEmpty ? nil : $0.artist } ?? artist) : artist, duration: duration, key: key, useSaved: useSaved)
                return
            }
            self.statusLabel.text = self.ru ? "Узнаю песню…" : "Identifying the song…"
            self.view.setNeedsLayout()
            let holder = MetaDisposable()
            self.recognitionDisposable = holder
            holder.set(vgSongFilePath(context: self.context, fileReference: fileReference, completion: { [weak self] path in
                vgShazamIdentify(path: path, fileId: fileId, completion: { [weak self] found in
                    guard let self, self.loadedKey == key else {
                        return
                    }
                    var match = found
                    if let candidate = match, vgScriptKind(title + " " + artist).cjk == 0, vgScriptKind(title + artist).letters > 0, vgScriptKind(candidate.title + " " + candidate.artist).cjk > 0 {
                        match = nil // item 274: another writing system than the file's own name, a wrong guess
                    }
                    if let match {
                        self.applyShazamMatch(match, title: title, artist: artist, fileId: fileId, key: key)
                    }
                    self.vgFindLyrics(title: match?.title ?? title, artist: match.flatMap { $0.artist.isEmpty ? nil : $0.artist } ?? artist, duration: duration, key: key, useSaved: useSaved)
                })
            }))
            return
        }
        self.vgFindLyrics(title: title, artist: artist, duration: duration, key: key, useSaved: useSaved)
    }

    /// Shows the name Shazam heard where the song's tags had none, and its cover where the song has none.
    private func applyShazamMatch(_ match: VGShazamMatch, title: String, artist: String, fileId: Int64, key: String) {
        if title.isEmpty || artist.isEmpty || vgLooksLikeFileName(title) {
            self.titleLabel.text = match.title
            if !match.artist.isEmpty {
                self.artistLabel.text = match.artist
            }
            self.view.setNeedsLayout()
        }
        let accountId = self.accountId
        if self.bigCover.contentMode == .center && VGCustomCovers.cover(fileId: fileId, accountId) == nil && VGDownloads.cover(fileId: fileId, accountId) == nil {
            vgShazamArtwork(match, completion: { [weak self] image in
                guard let self, let image, self.loadedKey == key, self.bigCover.contentMode == .center else {
                    return
                }
                VGDownloads.saveCover(image, fileId: fileId, accountId)
                self.applyArt(image, seed: key)
            })
        }
    }

    private func vgFindLyrics(title: String, artist: String, duration: Double, key: String, useSaved: Bool) {
        if title.isEmpty {
            // A voice message or a file without a title: no lyrics to look for (words are never generated, by his choice)
            self.showLyrics([])
            return
        }
        self.statusLabel.text = self.ru ? "Ищу текст песни…" : "Looking for the lyrics…"
        self.view.setNeedsLayout()
        vgFetchLyrics(title: title, artist: artist, duration: duration, completion: { [weak self] lines in
            guard let self, self.loadedKey == key else {
                return
            }
            if lines.isEmpty, let fileReference = self.currentFileReference {
                // MARK: VGRAM — item 258: nothing in the lyrics libraries, so the words are heard from the song itself
                // on the phone (Telegram's TinyASR); where the phone can't, the song stays without lyrics
                self.recognizeSongWords(fileReference: fileReference, key: key)
                return
            }
            if let fileId = self.currentFileId {
                VGDownloads.saveLyrics(lines, fileId: fileId, self.accountId)
            }
            self.showLyrics(lines)
        })
    }

    /// Item 258: the song's words heard on the phone, with their times, when no lyrics were found anywhere.
    private func recognizeSongWords(fileReference: FileMediaReference, key: String) {
        guard VGSongRecognition.isSupported else {
            self.showLyrics([])
            return
        }
        self.statusLabel.text = self.ru ? "Текст не нашёлся. Слушаю песню на телефоне…" : "No lyrics found. Listening to the song on the phone…"
        self.view.setNeedsLayout()
        let holder = MetaDisposable()
        self.recognitionDisposable?.dispose()
        self.recognitionDisposable = holder
        let ru = self.ru
        holder.set(vgSongFilePath(context: self.context, fileReference: fileReference, completion: { [weak self, weak holder] path in
            guard let self, let holder, self.loadedKey == key else {
                return
            }
            let cancel = VGSongRecognition.start(context: self.context, path: path, ru: ru, status: { [weak self] text in
                guard let self, self.loadedKey == key, self.lines.isEmpty else {
                    return
                }
                self.statusLabel.text = text
                self.view.setNeedsLayout()
            }, completion: { [weak self] lines in
                guard let self, self.loadedKey == key else {
                    return
                }
                if lines.isEmpty {
                    self.showLyrics([])
                    return
                }
                if let fileId = self.currentFileId {
                    VGDownloads.saveLyrics(lines, fileId: fileId, self.accountId)
                }
                self.showLyrics(lines)
                self.vgToast(ru ? "Слова распознаны на телефоне, могут быть неточными" : "Words recognised on the phone, they may be inexact")
            })
            holder.set(ActionDisposable {
                Queue.mainQueue().async {
                    cancel()
                }
            })
        }))
    }

    private func applyAlignedLyrics(_ aligned: [VGLyricsLine]) {
        let sameText = self.isSynced && self.lines.count == aligned.count && zip(self.lines, aligned).allSatisfy { $0.text == $1.text }
        if sameText {
            // The labels stay; only the times change
            self.lines = aligned
            if let fileId = self.currentFileId { VGRAMLiveLyricsRuntime.shared.prepared(accountId: self.accountId, fileId: fileId, lines: self.lines) }
            self.currentIndex = -2
        } else {
            self.showLyrics(aligned)
        }
    }

    private func showLyrics(_ lines: [VGLyricsLine], fromTiming: Bool = false) {
        if !fromTiming {
            self.timingGeneration += 1
            self.alignCancel?()
            self.alignCancel = nil
            self.evenTimedKey = nil
        }
        self.lines = vgWithInterludeDots(lines)
        if let fileId = self.currentFileId { VGRAMLiveLyricsRuntime.shared.prepared(accountId: self.accountId, fileId: fileId, lines: self.lines) }
        if !fromTiming && !lines.isEmpty {
            self.timingGeneration += 1
            let generation = self.timingGeneration
            Queue.mainQueue().after(0.25, { [weak self] in
                guard let self, self.timingGeneration == generation else { return }
                if lines.first?.time != nil {
                    self.alignLyricsByEar(manual: false)
                } else if !lines.isEmpty {
                    self.timeLyricsByEar(lines)
                }
            })
        }
        self.statusLabel.text = lines.isEmpty ? (self.ru ? "Текст этой песни не нашёлся" : "No lyrics found for this song") : nil
        if lines.isEmpty { self.setLyricsOnly(false) }
        if lines.isEmpty && self.lyricsMode && self.view.bounds.width <= self.view.bounds.height {
            self.lyricsMode = false
            self.updateLyricsMode(animated: true)
        }
        self.rebuildLines()
        self.view.setNeedsLayout()
    }

    private var isSynced: Bool {
        return self.lines.first?.time != nil
    }

    private func lineFont(landscape: Bool) -> UIFont {
        let width = self.lyricsScroll.bounds.width
        let size: CGFloat = landscape ? min(36, max(20, floor(width * 0.065))) : (width > 0 && width < 360 ? 25 : 30)
        return .systemFont(ofSize: size, weight: .bold)
    }

    private func rebuildLines() {
        for label in self.lineLabels {
            label.removeFromSuperview()
        }
        self.lineLabels = []
        for (_, label) in self.subLabels {
            label.removeFromSuperview()
        }
        self.subLabels = [:]
        self.backingTexts = [:]
        self.mainTexts = [:]
        self.translatedTexts = [:]
        self.translationDisposable?.dispose()
        self.currentIndex = -2
        let font = self.lineFont(landscape: self.view.bounds.width > self.view.bounds.height)
        for (index, line) in self.lines.enumerated() {
            let label = UILabel()
            label.numberOfLines = 0
            label.font = self.isSynced ? font : .systemFont(ofSize: 22.0, weight: .bold)
            let split = vgSplitBackingVocals(line.text)
            self.mainTexts[index] = split.main
            if let backing = split.backing {
                self.backingTexts[index] = backing
            }
            label.text = split.main
            label.textColor = UIColor(white: 1.0, alpha: self.isSynced ? 0.6 : 0.9)
            label.tag = index
            label.isUserInteractionEnabled = self.isSynced
            label.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.lineTapped(_:))))
            self.lyricsScroll.addSubview(label)
            self.lineLabels.append(label)
        }
        self.updateSubLabels()
        if self.showsTranslation {
            self.requestTranslation()
        }
        // MARK: VGRAM — item 274: what to do when the found lyrics are of another song
        self.hintLabel.removeFromSuperview()
        if !self.lines.isEmpty {
            self.hintLabel.numberOfLines = 0
            self.hintLabel.font = UIFont.systemFont(ofSize: 14.0, weight: .regular)
            self.hintLabel.textColor = UIColor(white: 1.0, alpha: 0.45)
            self.hintLabel.text = self.ru ? "Текст не от этой песни? Нажми «…» → «Изменить песню», поправь название и исполнителя — текст найдётся заново по ним. Или «…» → «Найти текст заново»." : "Lyrics of another song? Tap «…» → Edit the song and fix the title and artist: the lyrics are looked up again by them. Or «…» → Look up the lyrics again."
            self.lyricsScroll.addSubview(self.hintLabel)
        }
        self.layoutLines()
    }

    private func layoutLines() {
        let width = self.lyricsScroll.bounds.width - 48.0
        guard width > 0.0 else {
            return
        }
        var y: CGFloat = self.isSynced ? ceil(self.lyricsScroll.bounds.height * 0.32) : (self.lyricsOnly ? 56 : 16)
        for (index, label) in self.lineLabels.enumerated() {
            if self.isSynced {
                let font = self.lineFont(landscape: self.view.bounds.width > self.view.bounds.height)
                if label.font.pointSize != font.pointSize {
                    label.font = font
                    label.attributedText = nil
                    label.text = self.mainTexts[index] ?? self.lines[index].text
                }
            }
            let size = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            label.bounds = CGRect(x: 0.0, y: 0.0, width: width, height: ceil(size.height))
            label.center = CGPoint(x: 24.0 + width / 2.0, y: y + ceil(size.height) / 2.0)
            y += ceil(size.height)
            if let subLabel = self.subLabels[index] {
                let subSize = subLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
                subLabel.frame = CGRect(x: 24.0, y: y + 4.0, width: width, height: ceil(subSize.height))
                y += ceil(subSize.height) + 4.0
            }
            y += self.view.bounds.width > self.view.bounds.height ? 14 : 20
        }
        if !self.lyricsOnly, self.hintLabel.superview != nil {
            let size = self.hintLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            self.hintLabel.frame = CGRect(x: 24.0, y: y + 8.0, width: width, height: ceil(size.height))
            y += ceil(size.height) + 34.0
        }
        self.lyricsScroll.contentSize = CGSize(width: self.lyricsScroll.bounds.width, height: y + self.lyricsScroll.bounds.height * (self.isSynced ? 0.68 : 0.15))
    }

    private func currentTime() -> Double? {
        guard let status = self.status else {
            return nil
        }
        // MediaPlayer already publishes the render timebase. Never reapply a
        // second route delay that vanishes on pause or changes during playback.
        let now = CACurrentMediaTime()
        guard status.timestamp.isFinite else { return nil }
        var position = status.timestamp
        if case .playing = status.status, status.generationTimestamp > 0.0, status.baseRate.isFinite {
            position += max(0.0,now - status.generationTimestamp) * status.baseRate
        }
        return max(0.0, status.duration > 0.0 ? min(status.duration, position) : position)
    }

    fileprivate func step() {
        guard let status = self.status else {
            return
        }
        let duration = max(status.duration, 0.0)
        // MARK: VGRAM — while the bar is dragged, the words follow it (item 224): the line at that second shows, so the
        // place to let go is seen by its words, like Apple Music
        let time = (self.isScrubbing && duration > 0.0) ? Double(self.progressSlider.value) * duration : (self.currentTime() ?? 0.0)
        let lyricsTime = time - self.lyricsOffset // MARK: VGRAM — item 264: the song's own shift of its lyrics
        if self.isScrubbing {
            self.userScrolledAt = 0.0
        }
        if !self.isScrubbing, duration > 0.0 {
            self.progressSlider.value = Float(min(1.0, max(0.0, time / duration)))
            self.elapsedLabel.text = vgFormatTime(time)
            self.remainingLabel.text = "−" + vgFormatTime(max(0.0, duration - time))
        }
        self.checkBeat(time: time)
        // Avoid typesetting hidden lyrics at display-link frequency.
        guard self.isSynced, self.lines.count == self.lineLabels.count, !self.lyricsScroll.isHidden else { return }
        var lower = 0
        var upper = self.lines.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if let stamp = self.lines[middle].time, stamp <= lyricsTime {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        let index = lower - 1
        if index != self.currentIndex {
            self.currentIndex = index
            self.followLine = true
            let motion = !self.isScrubbing && !UIAccessibility.isReduceMotionEnabled
            // One timestamp owns the entire label, including every wrapped row.
            for (i, label) in self.lineLabels.enumerated() {
                let active = i == index
                if active {
                    label.layer.shadowColor = VGQuartz.tint(VGQuartz.color, dark:true).cgColor
                    label.layer.shadowOffset = .zero
                    label.layer.shadowRadius = 6
                    label.layer.shadowOpacity = 0.32
                    if motion {
                        let lift = CAKeyframeAnimation(keyPath:"transform.scale")
                        lift.values = [0.982, 0.997, 1.0]
                        lift.keyTimes = [0, 0.64, 1]
                        lift.duration = 0.32
                        label.layer.add(lift, forKey:"vgLine")
                    }
                } else if label.layer.shadowOpacity != 0 {
                    label.layer.shadowOpacity = 0
                    label.layer.removeAnimation(forKey:"vgBeat")
                    label.layer.removeAnimation(forKey:"vgLine")
                }
                label.textColor = .white
                let distance = abs(i - index)
                // Let UILabel render at native resolution, varying only the emphasis.
                let opacity: CGFloat = index < 0 ? 0.68 : (active ? 1 : (distance == 1 ? 0.68 : 0.50))
                let update: () -> Void = {
                    label.alpha = opacity
                    self.subLabels[i]?.alpha = active || index < 0 ? 1 : 0.6
                }
                if active || !motion {
                    label.layer.removeAnimation(forKey: "opacity")
                    UIView.performWithoutAnimation(update)
                } else if label.alpha != opacity {
                    UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction], animations: update)
                }
            }
        }
        if self.followLine, !self.lyricsScroll.isTracking, !self.lyricsScroll.isDecelerating,
           CACurrentMediaTime() - self.userScrolledAt > 3.0 {
            self.followLine = false
            let top = index < 0 ? 0.0 : self.lineLabels[index].frame.minY - self.lyricsScroll.bounds.height * 0.32
            let last = max(0.0, self.lyricsScroll.contentSize.height - self.lyricsScroll.bounds.height)
            let animate = !self.isScrubbing && !UIAccessibility.isReduceMotionEnabled
            self.lyricsScroll.setContentOffset(CGPoint(x: 0.0, y: min(last, max(0.0, top))), animated: animate)
        }
    }

    @objc private func lineTapped(_ recognizer: UITapGestureRecognizer) {
        guard let index = recognizer.view?.tag, index < self.lines.count, let time = self.lines[index].time else {
            return
        }
        self.userScrolledAt = 0.0
        self.context.sharedContext.mediaManager.playlistControl(.seek(max(0.0, time + self.lyricsOffset)), type: .music)
    }

    // MARK: VGRAM — item 264: lyrics whose times run early or late for this file (another version's timing) get a
    // shift of their own, kept per song. It is found by ear on the phone (TinyASR hears the first two minutes and the
    // found lines are matched to the heard words), and can be nudged by hand in the «…» menu.
    private var lyricsOffset: Double {
        guard let fileId = self.currentFileId else {
            return 0.0
        }
        return UserDefaults.standard.double(forKey: "vadogram.lyricsOffset.\(fileId)")
    }

    private func adjustLyricsByHand(_ value: Double) {
        self.timingGeneration += 1
        self.alignCancel?()
        self.alignCancel = nil
        if let id = self.currentFileId { UserDefaults.standard.set(true,forKey:"vadogram.manualTiming.\(id)") }
        self.setLyricsOffset(value, toast: true)
    }

    private func setLyricsOffset(_ value: Double, toast: Bool) {
        guard let fileId = self.currentFileId else {
            return
        }
        let rounded = (value * 1000.0).rounded() / 1000.0
        UserDefaults.standard.set(rounded, forKey: "vadogram.lyricsOffset.\(fileId)")
        UserDefaults.standard.set(true, forKey: "vadogram.lyricsAligned.\(fileId)")
        self.currentIndex = -2
        self.followLine = true
        if toast {
            let text = rounded == 0.0 ? (self.ru ? "Текст без сдвига" : "No shift") : String(format: self.ru ? "Текст сдвинут на %@%.1f с" : "Lyrics shifted by %@%.1f s", rounded > 0.0 ? "+" : "−", abs(rounded))
            self.vgToast(text)
        }
    }

    private var alignCancel: (() -> Void)?
    private var lastAlbumArt: SharedMediaPlaybackAlbumArt?

    /// Item 265: the song's own name, performer and cover.
    private func editSong() {
        guard let fileId = self.currentFileId else {
            return
        }
        var fileTitle = ""
        var fileArtist = ""
        if let file = self.currentFileReference?.media {
            for attribute in file.attributes {
                if case let .Audio(_, _, title, performer, _) = attribute {
                    fileTitle = title ?? ""
                    fileArtist = performer ?? ""
                }
            }
        }
        vgPresentSongEditor(from: self, fileId: fileId, accountId: self.accountId, title: fileTitle, artist: fileArtist, shownTitle: self.titleLabel.text ?? fileTitle, shownArtist: self.artistLabel.text ?? fileArtist, cover: self.coverImage, ru: self.ru, saved: { [weak self] in
            guard let self, self.currentFileId == fileId else {
                return
            }
            let tag = VGSongTags.get(fileId: fileId)
            let title = (tag?.title.isEmpty == false ? tag?.title : nil) ?? fileTitle
            let artist = (tag?.artist.isEmpty == false ? tag?.artist : nil) ?? fileArtist
            self.titleLabel.text = title.isEmpty ? (self.ru ? "Без названия" : "Untitled") : title
            self.artistLabel.text = artist
            let key = self.trackKey(title: title, artist: artist)
            if key != self.loadedKey {
                self.loadedKey = key
                self.loadArt(fileReference: self.currentFileReference, albumArt: self.lastAlbumArt, seed: key)
                self.loadLyrics(title: title, artist: artist, duration: self.status?.duration ?? 0.0, useSaved: false)
            } else {
                self.loadArt(fileReference: self.currentFileReference, albumArt: self.lastAlbumArt, seed: key)
            }
            self.view.setNeedsLayout()
        })
    }

    /// Item 266: plain lyrics (found without times, or the user's own) laid out in time by what the phone hears, then
    /// kept with the song, so the next time they light up at once.
    private func timeLyricsByEar(_ plain: [VGLyricsLine]) {
        guard let fileId = self.currentFileId, let key = self.loadedKey, self.lines.count == plain.count, self.lines.first?.time == nil else {
            return
        }
        // MARK: VGRAM — item 275: whatever happens, the lyrics end up in time (they light up and scroll by themselves):
        // heard from the singing when the phone can, otherwise laid out by the lines' lengths over the song
        let generation = self.timingGeneration
        let applyEven: ([VGHeardWord]) -> Void = { [weak self] heard in
            guard let self, self.timingGeneration == generation, self.loadedKey == key, self.currentFileId == fileId,
                  self.lines.first?.time == nil || self.evenTimedKey == key else {
                return
            }
            let duration = self.status?.duration ?? 0.0
            let even = vgTimeLinesEvenly(lines: plain, duration: duration, heard: heard)
            if even.first?.time != nil {
                self.evenTimedKey = key
                self.showLyrics(even, fromTiming: true)
            }
        }
        let applyEvenSoon: () -> Void = { [weak self] in
            for delay in [0.0, 1.5, 4.0] {
                Queue.mainQueue().after(delay, { [weak self] in
                    guard let self, self.loadedKey == key, self.lines.first?.time == nil else {
                        return
                    }
                    applyEven([])
                })
            }
        }
        guard VGSongRecognition.isSupported, let fileReference = self.currentFileReference else {
            applyEvenSoon()
            return
        }
        if VGUserLyrics.load(fileId:fileId) == nil && UserDefaults.standard.bool(forKey: "vadogram.lyricsTimedFailed.\(fileId)") {
            applyEvenSoon()
            return
        }
        self.alignCancel?()
        let ru = self.ru
        let accountId = self.accountId
        let holder = MetaDisposable()
        holder.set(vgSongFilePath(context: self.context, fileReference: fileReference, completion: { [weak self] path in
            guard let self, self.loadedKey == key else {
                return
            }
            let cancel = VGSongRecognition.start(context: self.context, path: path, ru: ru, maxDuration: VGSongRecognition.defaultMaxDuration, status: { _ in }, words: { [weak self] heard in
                guard let self, self.timingGeneration == generation, self.loadedKey == key, self.currentFileId == fileId else { return }
                DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                    let timed = vgTimeLinesByEar(lines:plain, heard:heard).map { aligned in
                        let detailed = vgTimeWordsByEar(lines:aligned, heard:heard, offset:0) ?? aligned
                        // A loose match at a line boundary must not break binary search.
                        for i in detailed.indices where i > 0 {
                            if (detailed[i].time ?? 0) <= (detailed[i-1].time ?? 0) { return aligned }
                        }
                        return detailed
                    }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.timingGeneration == generation, self.loadedKey == key, self.currentFileId == fileId else { return }
                        guard let timed else {
                            if !heard.isEmpty {
                                UserDefaults.standard.set(true, forKey: "vadogram.lyricsTimedFailed.\(fileId)")
                            }
                            applyEven(heard)
                            return
                        }
                        UserDefaults.standard.set(true, forKey: "vadogram.lyricsAligned.\(fileId)")
                        UserDefaults.standard.set(true, forKey: "vadogram.lyricsWordsTried2.\(fileId)")
                        UserDefaults.standard.set(true, forKey: "vadogram.lyricsWordsTried3.\(fileId)")
                        if VGUserLyrics.load(fileId: fileId) != nil {
                            VGUserLyrics.save(timed, fileId: fileId)
                        } else {
                            VGDownloads.saveLyrics(timed, fileId: fileId, accountId)
                        }
                        guard self.lines.first?.time == nil || self.evenTimedKey == key else {
                            return
                        }
                        self.evenTimedKey = nil
                        self.showLyrics(timed, fromTiming: true)
                    }
                }
            })
            holder.set(ActionDisposable {
                Queue.mainQueue().async {
                    cancel()
                }
            })
        }))
        self.alignCancel = {
            holder.dispose()
        }
        // Until the singing is heard, the lines already move along by their lengths (once the song's length is known)
        for delay in [0.3, 1.5, 4.0] {
            Queue.mainQueue().after(delay, { [weak self] in
                guard let self, self.loadedKey == key, self.lines.first?.time == nil else {
                    return
                }
                applyEven([])
            })
        }
    }

    private func saveVocalTiming(_ timed:[VGLyricsLine],fileId:Int64) {
        if VGUserLyrics.load(fileId:fileId) != nil {
            VGUserLyrics.save(timed,fileId:fileId)
        } else {
            VGDownloads.saveLyrics(timed,fileId:fileId,self.accountId)
        }
        self.setLyricsOffset(0,toast:false)
        UserDefaults.standard.removeObject(forKey:"vadogram.manualTiming.\(fileId)")
        UserDefaults.standard.set(vgTimingStamp(timed),forKey:"vadogram.vocal4.\(fileId)")
        let withDots = vgWithInterludeDots(timed)
        if withDots.count == self.lines.count && zip(withDots, self.lines).allSatisfy({ $0.text == $1.text }) {
            self.lines = withDots
            self.currentIndex = -2
        } else {
            self.showLyrics(timed, fromTiming: true)
        }
    }

    private func vgTimingStamp(_ input:[VGLyricsLine]) -> String {
        let lines = input.filter { $0.text != "•••" }
        return lines.map { line in
            let millis = String(format:"%.3f",line.time ?? 0)
            return "\(millis)/\(line.words.count)/\(line.text.utf8.count)"
        }.joined(separator:",")
    }

    private func alignLyricsByEar(manual: Bool) {
        guard self.isSynced, let fileReference = self.currentFileReference, let fileId = self.currentFileId, let key = self.loadedKey else {
            if manual {
                self.vgToast(self.ru ? "У этого текста нет времени строк" : "These lyrics have no line times")
            }
            return
        }
        guard VGSongRecognition.isSupported else {
            if manual {
                self.vgToast(self.ru ? "Этот телефон не умеет слушать песню" : "This phone can't listen to the song")
            }
            return
        }
        if !manual {
            if UserDefaults.standard.bool(forKey:"vadogram.manualTiming.\(fileId)") { return }
            if UserDefaults.standard.string(forKey:"vadogram.vocal4.\(fileId)") == vgTimingStamp(self.lines) { return }
        }
        self.alignCancel?()
        self.timingGeneration += 1
        let generation = self.timingGeneration
        let lines = self.lines.filter { $0.text != "•••" }
        let ru = self.ru
        if manual {
            self.vgToast(ru ? "Слушаю песню, чтобы подогнать текст…" : "Listening to the song to fit the lyrics…")
        }
        let holder = MetaDisposable()
        holder.set(vgSongFilePath(context: self.context, fileReference: fileReference, completion: { [weak self] path in
            guard let self, self.loadedKey == key else {
                return
            }
            guard self.timingGeneration == generation, self.currentFileId == fileId else { return }
            let cancel = VGSongRecognition.start(context:self.context,path:path,ru:ru,maxDuration:VGSongRecognition.defaultMaxDuration,status:{ _ in },words:{ [weak self] heard in
                guard let self, self.timingGeneration == generation, self.loadedKey == key, self.currentFileId == fileId else { return }
                DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                    let timed = vgAlignRecording(lines,heard:heard)
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.timingGeneration == generation, self.loadedKey == key, self.currentFileId == fileId else { return }
                        if let timed {
                            self.saveVocalTiming(timed,fileId:fileId)
                            if manual { self.vgToast(ru ? "Текст синхронизирован" : "Lyrics synchronized") }
                        } else if manual {
                            self.vgToast(ru ? "Мало совпадений. Попробуй ручной сдвиг" : "Too few matches. Try a manual offset")
                        }
                    }
                }
            })
            holder.set(ActionDisposable {
                Queue.mainQueue().async {
                    cancel()
                }
            })
        }))
        self.alignCancel = {
            holder.dispose()
        }
    }

    private func updateLyricsMode(animated: Bool) {
        self.followLine = true
        self.lyricsButton.backgroundColor = self.lyricsMode ? UIColor(white: 1.0, alpha: 0.22) : .clear
        self.queueButton.backgroundColor = self.queueMode ? UIColor(white: 1.0, alpha: 0.22) : .clear
        self.queueButton.layer.cornerRadius = 22.0
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.25, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: {
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
            })
        } else {
            self.view.setNeedsLayout()
        }
    }

    // MARK: Buttons
    private func updatePlayButton() {
        var playing = false
        if let status = self.status, case .playing = status.status {
            playing = true
        }
        self.symbolButton(self.playButton, playing ? "pause.fill" : "play.fill", size: 36.0)
    }

    private var favoriteKey: String {
        return self.loadedKey == nil ? "" : "\(self.songTitle)|\(self.songArtist)"
    }

    private func updateStar() {
        let favorites = UserDefaults.standard.stringArray(forKey: "vadogram.favoriteSongs") ?? []
        var on = !self.favoriteKey.isEmpty && favorites.contains(self.favoriteKey)
        if let messageId = self.currentMessageId {
            on = vgFavoriteSongContains(accountId: self.accountId, messageId: messageId)
        }
        self.symbolButton(self.starButton, on ? "star.fill" : "star", size: 20.0)
    }

    // MARK: VGRAM — the star puts the song into the «Избранное» playlist (item 192)
    @objc private func starPressed() {
        var favorites = UserDefaults.standard.stringArray(forKey: "vadogram.favoriteSongs") ?? []
        if let messageId = self.currentMessageId {
            let on = vgFavoriteSongToggle(accountId: self.accountId, messageId: messageId)
            if !on, let index = favorites.firstIndex(of: self.favoriteKey) {
                favorites.remove(at: index)
            }
        } else {
            guard !self.favoriteKey.isEmpty else {
                return
            }
            if let index = favorites.firstIndex(of: self.favoriteKey) {
                favorites.remove(at: index)
            } else {
                favorites.append(self.favoriteKey)
            }
        }
        UserDefaults.standard.set(favorites, forKey: "vadogram.favoriteSongs")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        self.updateStar()
        // MARK: VGRAM — item 255: say where the song went
        if let messageId = self.currentMessageId {
            let on = vgFavoriteSongContains(accountId: self.accountId, messageId: messageId)
            self.vgToast(on ? (self.ru ? "Добавлено в «Избранное»" : "Added to Favorites") : (self.ru ? "Убрано из «Избранного»" : "Removed from Favorites"))
        }
    }

    private func vgToast(_ text: String) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        self.context.sharedContext.presentGlobalController(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: 2.0, customUndoText: nil), action: { _ in return false }), nil)
    }

    private func currentDownloadId() -> String? {
        guard let messageId = self.currentMessageId else {
            return nil
        }
        let realId = vgRealSongId(messageId)
        return "\(realId.peerId.toInt64()):\(realId.namespace):\(realId.id)"
    }

    private func updateDownloadButton() {
        guard let id = self.currentDownloadId() else {
            self.downloadButton.isHidden = true
            return
        }
        self.downloadButton.isHidden = false
        let symbol: String
        if VGDownloads.isDownloaded(id, self.accountId) {
            symbol = "checkmark.circle.fill"
        } else if VGDownloads.isInProgress(id) {
            symbol = "ellipsis.circle"
        } else {
            symbol = "arrow.down.circle"
        }
        self.symbolButton(self.downloadButton, symbol, size: 20.0)
    }

    // MARK: VGRAM — item 255: «Скачать» right in the player; the song shows up in «Загружено»
    @objc private func downloadPressed() {
        guard let message = self.currentMessage, let id = self.currentDownloadId() else {
            return
        }
        if VGDownloads.isDownloaded(id, self.accountId) {
            self.vgToast(self.ru ? "Песня уже в «Загружено»" : "Already in Downloaded")
            return
        }
        if VGDownloads.isInProgress(id) {
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        self.vgToast(self.ru ? "Скачиваю в «Загружено»…" : "Downloading to Downloaded…")
        VGDownloads.download(context: self.context, message: message, completion: { [weak self] ok in
            guard let self else {
                return
            }
            self.updateDownloadButton()
            self.vgToast(ok ? (self.ru ? "Скачано: песня в «Загружено»" : "Downloaded: the song is in Downloaded") : (self.ru ? "Не получилось скачать" : "Couldn't download"))
        })
        self.updateDownloadButton()
    }

    @objc private func toggleShuffle() {
        self.context.sharedContext.mediaManager.playlistControl(.setOrder(self.playOrder == .random ? .regular : .random), type: .music)
    }

    @objc private func cycleRepeat() {
        let next: MusicPlaybackSettingsLooping
        switch self.playLooping {
        case .none: next = .all
        case .all: next = .item
        case .item: next = .none
        }
        self.context.sharedContext.mediaManager.playlistControl(.setLooping(next), type: .music)
    }

    private func updatePlaybackModes() {
        self.symbolButton(self.shuffleButton, "shuffle", size: 19)
        self.symbolButton(self.repeatButton, self.playLooping == .item ? "repeat.1" : "repeat", size: 19)
        self.shuffleButton.accessibilityLabel = self.ru ? "Перемешать" : "Shuffle"
        self.repeatButton.accessibilityLabel = self.ru ? "Повтор" : "Repeat"
        let off = self.ru ? "Выключено" : "Off"
        self.shuffleButton.accessibilityValue = self.playOrder == .random ? (self.ru ? "Включено" : "On") : off
        switch self.playLooping {
        case .none: self.repeatButton.accessibilityValue = off
        case .all: self.repeatButton.accessibilityValue = self.ru ? "Вся очередь" : "All songs"
        case .item: self.repeatButton.accessibilityValue = self.ru ? "Одна песня" : "One song"
        }
        for (button, on) in [(self.shuffleButton, self.playOrder == .random), (self.repeatButton, self.playLooping != .none)] {
            button.layer.cornerRadius = 14
            button.backgroundColor = on ? UIColor.white.withAlphaComponent(0.94) : .clear
            button.tintColor = on ? .black : .white
            button.accessibilityTraits = on ? [.button, .selected] : .button
        }
    }

    @objc private func duetSessionChanged() {
        if isViewLoaded { updateMoreMenu() }
    }

    /// These providers expose track metadata/search, not an authorized full-lyrics
    /// import API. Open them only after a deliberate tap; the current lyrics and
    /// local timings stay unchanged.
    private func openLyricsService(_ service: VGLyricsService) {
        var title = self.songTitle
        var artist = self.songArtist
        var appleTrackURL: String?
        if let fileId = self.currentFileId,
           VGSongTags.get(fileId: fileId) == nil,
           let match = VGShazamCache.match(fileId: fileId), !match.title.isEmpty {
            let titleMatches = vgCleanSongTitle(match.title).caseInsensitiveCompare(vgCleanSongTitle(title)) == .orderedSame
            let metadataMissing = title.isEmpty || vgLooksLikeFileName(title) || artist.isEmpty
            let artistMatches = artist.isEmpty || vgSameArtist(match.artist, artist)
            let scriptMatches = vgScriptKind(title + artist).letters == 0 || vgScriptKind(title + artist).cjk != 0 ||
                vgScriptKind(match.title + match.artist).cjk == 0
            if scriptMatches && ((titleMatches && artistMatches) || (metadataMissing && (title.isEmpty || vgLooksLikeFileName(title) || titleMatches))) {
                title = match.title
                if !match.artist.isEmpty { artist = match.artist }
                appleTrackURL = match.appleMusicURL
            }
        }
        let storefront: String
        if #available(iOS 16.0, *) {
            storefront = Locale.current.region?.identifier ?? "us"
        } else {
            storefront = Locale.current.regionCode ?? "us"
        }
        guard let url = service.url(title: title, artist: artist, storefront: storefront, appleTrackURL: appleTrackURL) else {
            self.vgToast(self.ru ? "Сначала укажи название песни." : "Enter the song title first.")
            return
        }
        self.context.sharedContext.applicationBindings.openUrl(url.absoluteString)
    }

    private func updateMoreMenu() {
        let copy = UIAction(title: self.ru ? "Скопировать название" : "Copy the title", image: UIImage(systemName: "doc.on.doc"), handler: { [weak self] _ in
            guard let self else {
                return
            }
            UIPasteboard.general.string = [self.artistLabel.text ?? "", self.titleLabel.text ?? ""].filter { !$0.isEmpty }.joined(separator: " — ")
        })
        let reload = UIAction(title: self.ru ? "Найти текст заново" : "Look up the lyrics again", image: UIImage(systemName: "arrow.clockwise"), handler: { [weak self] _ in
            guard let self, self.loadedKey != nil else { return }
            self.loadLyrics(title: self.songTitle, artist: self.songArtist, duration: self.status?.duration ?? 0.0, useSaved: false)
        })
        let queue = UIAction(title: self.ru ? "Очередь песен" : "Up next", image: UIImage(systemName: "list.bullet"), handler: { [weak self] _ in
            self?.queuePressed()
        })
        let lyricsServices = UIMenu(title: self.ru ? "Открыть в сервисе (без импорта)" : "Open in service (no import)", image: UIImage(systemName: "arrow.up.right.square"), children: VGLyricsService.allCases.map { service in
            UIAction(title: service.name, image: UIImage(systemName: "music.note")) { [weak self] _ in
                self?.openLyricsService(service)
            }
        })
        let own = UIAction(title: self.ru ? "Свой текст песни" : "My own lyrics", image: UIImage(systemName: "text.quote"), handler: { [weak self] _ in
            self?.editOwnLyrics()
        })
        // MARK: VGRAM — item 264: the shift of the lyrics' times for this song
        let earlier = UIAction(title: self.ru ? "Текст раньше на 0,5 с" : "Lyrics 0.5 s earlier", image: UIImage(systemName: "backward"), handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.adjustLyricsByHand(self.lyricsOffset - 0.5)
        })
        let later = UIAction(title: self.ru ? "Текст позже на 0,5 с" : "Lyrics 0.5 s later", image: UIImage(systemName: "forward"), handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.adjustLyricsByHand(self.lyricsOffset + 0.5)
        })
        let byEar = UIAction(title: self.ru ? "Подогнать под пение" : "Fit to the singing", image: UIImage(systemName: "waveform"), handler: { [weak self] _ in
            self?.alignLyricsByEar(manual: true)
        })
        let reset = UIAction(title: self.ru ? "Без сдвига" : "No shift", image: UIImage(systemName: "arrow.uturn.backward"), handler: { [weak self] _ in
            self?.adjustLyricsByHand(0.0)
        })
        let timing = UIMenu(title: self.ru ? "Время текста" : "Lyrics timing", image: UIImage(systemName: "clock.arrow.2.circlepath"), children: [byEar, earlier, later, reset])
        // MARK: VGRAM — item 265: the song's own name, performer and cover
        let edit = UIAction(title: self.ru ? "Изменить песню" : "Edit the song", image: UIImage(systemName: "pencil"), handler: { [weak self] _ in
            self?.editSong()
        })
        // MARK: VGRAM — item 270: play order and repeat, as in AyuGram's player
        let shuffle = UIAction(title: self.ru ? "Перемешать" : "Shuffle", image: UIImage(systemName: "shuffle"), state: self.playOrder == .random ? .on : .off, handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.toggleShuffle()
        })
        let reverse = UIAction(title: self.ru ? "Обратный порядок" : "Reverse order", image: UIImage(systemName: "arrow.up.arrow.down"), state: self.playOrder == .reversed ? .on : .off, handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.context.sharedContext.mediaManager.playlistControl(.setOrder(self.playOrder == .reversed ? .regular : .reversed), type: .music)
        })
        let repeatTitle: String
        let repeatImage: String
        switch self.playLooping {
        case .none:
            repeatTitle = self.ru ? "Повтор: выкл." : "Repeat: off"
            repeatImage = "repeat"
        case .all:
            repeatTitle = self.ru ? "Повтор: все" : "Repeat: all"
            repeatImage = "repeat"
        case .item:
            repeatTitle = self.ru ? "Повтор: эта песня" : "Repeat: this song"
            repeatImage = "repeat.1"
        }
        let repeatAction = UIAction(title: repeatTitle, image: UIImage(systemName: repeatImage), state: self.playLooping == .none ? .off : .on, handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.cycleRepeat()
        })
        let order = UIMenu(title: self.ru ? "Порядок и повтор" : "Order and repeat", image: UIImage(systemName: "shuffle"), children: [shuffle, repeatAction, reverse])
        let share = UIAction(title: self.ru ? "Поделиться" : "Share", image: UIImage(systemName: "square.and.arrow.up"), handler: { [weak self] _ in
            self?.shareSongFile()
        })
        // MARK: VGRAM — item 319: the translation's language is chosen; it shows small under each line
        let translate: UIMenuElement
        if self.showsTranslation {
            translate = UIAction(title: self.ru ? "Скрыть перевод" : "Hide the translation", image: UIImage(systemName: "character.bubble"), handler: { [weak self] _ in
                self?.toggleTranslation()
            })
        } else {
            let current = UserDefaults.standard.string(forKey: "vadogram.lyricsTranslateLang")
            translate = UIMenu(title: self.ru ? "Перевести текст на…" : "Translate the lyrics into…", image: UIImage(systemName: "character.bubble"), children: vgLyricsTranslateLanguages.map { language in
                return UIAction(title: self.ru ? language.ru : language.en, state: language.code == current ? .on : .off, handler: { [weak self] _ in
                    UserDefaults.standard.set(language.code, forKey: "vadogram.lyricsTranslateLang")
                    self?.translatedTexts = [:]
                    self?.toggleTranslation()
                })
            })
        }
        let prefs = UserDefaults.standard
        let look = UIMenu(title:self.ru ? "Фон плеера" : "Player background",children:["cover","violet","ink"].enumerated().map { index,key in
            let names = self.ru ? ["Обложка","Северное сияние","Графит"] : ["Artwork","Aurora","Graphite"]
            return UIAction(title:names[index],state:(prefs.string(forKey:"vg.player") ?? "cover") == key ? .on : .off) { [weak self] _ in
                prefs.set(key,forKey:"vg.player")
                guard let self else { return }
                self.applyPaletteColors(self.currentPalette,duration:0.35)
                self.updateMoreMenu()
            }
        })
        let sleep = self.makeSleepTimerMenu()
        let stats = UIAction(title:self.ru ? "Время прослушивания" : "Listening time") { [weak self] _ in
            guard let self else { return }
            let data = prefs.dictionary(forKey:"vg.listen.\(self.accountId)") as? [String:Int] ?? [:]
            let now = Date()
            let calendar = Calendar.current
            let message = [7,30,365].map { days -> String in
                let cutoff = calendar.date(byAdding:.day,value:1-days,to:calendar.startOfDay(for:now)) ?? now
                var total = 0
                for (day,seconds) in data where (Double(day) ?? 0) >= cutoff.timeIntervalSince1970 { total += seconds }
                return self.ru ? "\(days) дн. · \(total/3600) ч \(total/60%60) мин" : "\(days) days · \(total/3600) h \(total/60%60) min"
            }.joined(separator:"\n")
            let alert = UIAlertController(title:self.ru ? "Музыка" : "Music",message:message,preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"OK",style:.default))
            self.present(alert,animated:true)
        }
        let extras: [UIMenuElement] = [("vg.fade","Кроссфейд · 3 с","Crossfade · 3 s"),("vg.spectrum","Визуализатор","Visualizer"),("vg.island","Текст в Dynamic Island","Live lyrics")].map { key,ruTitle,enTitle in
            UIAction(title:self.ru ? ruTitle : enTitle,state:prefs.bool(forKey:key) ? .on : .off) { [weak self] _ in
                prefs.set(!prefs.bool(forKey:key),forKey:key)
                if key == "vg.spectrum" {
                    self?.spectrum.isHidden = !prefs.bool(forKey:key)
                    self?.loadedKey = nil
                }
                if key == "vg.island", !prefs.bool(forKey:key) { vgStopLyricsActivity() }
                self?.updateMoreMenu()
            }
        }
        var controls: [UIMenuElement] = [sleep, stats]
        if !VGQuartz.enabled { controls.insert(look, at:0) }
        controls.append(contentsOf: extras)
        let sound = UIMenu(title: self.ru ? "Плеер" : "Player", children: controls)
        // Rebuild at presentation, including when a shared audio post has changed in place.
        let music: UIDeferredMenuElement
        if #available(iOS 15.0, *) {
            music = UIDeferredMenuElement.uncached { [weak self] finish in finish(self?.songMenuItems() ?? []) }
        } else {
            music = UIDeferredMenuElement { [weak self] finish in finish(self?.songMenuItems() ?? []) }
        }
        self.moreButton.menu = UIMenu(children: [sound,edit,copy,own,lyricsServices,timing,reload,translate,queue,order,share,music])
    }

    private func songMenuItems() -> [UIMenuElement] {
        var activeActions: [UIMenuElement] = []
        if let room = VGDuet.session(context) {
            activeActions.append(UIAction(title: ru ? "Завершить совместное прослушивание" : "End shared listening", image: UIImage(systemName: "person.2.slash"), identifier: UIAction.Identifier("VGRAM.Player.EndListenTogether"), attributes: .destructive) { [weak self, weak room] _ in
                room?.requestEndConfirmation(presenter:self)
            })
        }
        guard let message = currentMessage,
              let file = message.media.compactMap({ $0 as? TelegramMediaFile }).first,
              !file.isVoice, !file.isInstantVideo, !file.isVideo else { return activeActions }
        let playlist = vgPlayerPlaylistMenu(context: context, message: message, host: self, ru: ru) { [weak self] name in
            guard let self else { return }
            self.updateStar()
            self.vgToast(self.ru ? "Добавлено в «\(name)»" : "Added to \(name)")
            self.updateMoreMenu()
        }
        if !activeActions.isEmpty { return activeActions + [playlist] }
        guard VGDuet.track(message) != nil else { return [playlist] }
        let together = UIAction(title: ru ? "Слушать вместе" : "Listen together", image: UIImage(systemName: "person.2.fill"), identifier: UIAction.Identifier("VGRAM.Player.ListenTogether")) { [weak self] _ in
            guard let self else { return }
            let context = self.context
            let close = self.closeAll
            vgKaraokeEnabled = false
            self.dismiss(animated: true) {
                close?()
                vgStartTogether(context: context, message: message)
            }
        }
        return [together, playlist]
    }

    private func makeSleepTimerMenu() -> UIMenu {
        let title = self.ru ? "Таймер сна" : "Sleep timer"
        let unit = self.ru ? "мин" : "min"
        let cancelTitle = self.ru ? "Отменить" : "Cancel"
        let presets: [Int] = [15, 30, 45, 60]
        var items: [UIMenuElement] = []
        for minutes in presets {
            let label = "\(minutes) \(unit)"
            let seconds: TimeInterval = TimeInterval(minutes * 60)
            let action = UIAction(title: label, handler: { _ in
                let deadline = Date().timeIntervalSince1970 + seconds
                UserDefaults.standard.set(deadline, forKey: "vg.sleepUntil")
            })
            items.append(action)
        }
        items.append(UIAction(title: cancelTitle, handler: { _ in
            UserDefaults.standard.removeObject(forKey: "vg.sleepUntil")
        }))
        return UIMenu(title: title, children: items)
    }

    /// Hands the song's file to the share sheet (Save to Files, AirDrop, other apps).
    private func shareSongFile() {
        guard let fileReference = self.currentFileReference else {
            return
        }
        let title = [self.artistLabel.text ?? "", self.titleLabel.text ?? ""].filter { !$0.isEmpty }.joined(separator: " - ")
        let ext = (fileReference.media.fileName as NSString?)?.pathExtension ?? ""
        let _ = vgSongFilePath(context: self.context, fileReference: fileReference, completion: { [weak self] path in
            guard let self else {
                return
            }
            let safe = String(title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" }.map(Character.init)).trimmingCharacters(in: .whitespaces)
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent((safe.isEmpty ? "song" : safe) + "." + (ext.isEmpty ? "mp3" : ext))
            try? FileManager.default.removeItem(at: url)
            guard (try? FileManager.default.copyItem(atPath: path, toPath: url.path)) != nil else {
                return
            }
            let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = self.moreButton
                popover.sourceRect = self.moreButton.bounds
            }
            self.present(activity, animated: true)
        })
    }

    /// Holding next or previous skips through the song, 4 seconds every quarter of a second, until let go.
    @objc private func skimHeld(_ recognizer: UILongPressGestureRecognizer) {
        let forward = recognizer.view === self.nextButton
        switch recognizer.state {
        case .began:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self.skimTimer?.invalidate()
            let timer = Foundation.Timer(timeInterval: 0.25, repeats: true, block: { [weak self] _ in
                guard let self, let time = self.currentTime() else {
                    return
                }
                let duration = self.status?.duration ?? 0.0
                var target = time + (forward ? 4.0 : -4.0)
                target = max(0.0, duration > 0.0 ? min(duration - 1.0, target) : target)
                self.context.sharedContext.mediaManager.playlistControl(.seek(target), type: .music)
            })
            RunLoop.main.add(timer, forMode: .common)
            self.skimTimer = timer
        case .ended, .cancelled, .failed:
            self.skimTimer?.invalidate()
            self.skimTimer = nil
        default:
            break
        }
    }

    // MARK: VGRAM — the song's words typed or pasted by the user (item 220): kept for this song for good, shown before
    // any found or recognised text, and laid out in time by the voice like found lyrics
    private func editOwnLyrics() {
        guard let fileId = self.currentFileId else {
            return
        }
        let current = (VGUserLyrics.load(fileId:fileId) ?? self.lines).filter { $0.text != "•••" }.map { $0.text }.joined(separator: "\n")
        let hasOwn = VGUserLyrics.load(fileId: fileId) != nil
        let editor = VGLyricsEditorController(text: current, ru: self.ru, canDelete: hasOwn, save: { [weak self] text in
            guard let self else {
                return
            }
            let rows = text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            let cleaned = rows.filter { !$0.isEmpty }
            let stamped = vgParseLyrics(synced: cleaned.joined(separator: "\n"), plain:nil)
            // Mixed plain and stamped lines must not silently discard any verses.
            let allStamped = !stamped.isEmpty && cleaned.allSatisfy { row in
                guard row.hasPrefix("["), let end = row.firstIndex(of:"]") else { return false }
                let tag = row[row.index(after: row.startIndex)..<end]
                return vgParseTimestamp(tag) != nil || ["ar:", "al:", "ti:", "by:", "offset:", "length:"].contains(where: { tag.lowercased().hasPrefix($0) })
            }
            if text == current && hasOwn && UserDefaults.standard.bool(forKey:"vadogram.manualTiming." + String(fileId)) { return }
            self.timingGeneration += 1
            for key in ["lyricsTimedFailed","vocal4","lyricsAligned","lyricsWordsTried2","lyricsWordsTried3","manualTiming"] {
                UserDefaults.standard.removeObject(forKey: "vadogram." + key + "." + String(fileId))
            }
            if allStamped { UserDefaults.standard.set(true, forKey: "vadogram.manualTiming." + String(fileId)) }
            let lines = allStamped ? stamped : cleaned.map { row in
                return VGLyricsLine(time: nil, text: row, words: row.split(separator: " ").map { VGLyricsWord(text: String($0), time: nil) })
            }
            if lines.isEmpty {
                VGUserLyrics.remove(fileId: fileId)
            } else {
                VGUserLyrics.save(lines, fileId: fileId)
            }
            self.reloadCurrentLyrics()
        }, delete: { [weak self] in
            VGUserLyrics.remove(fileId: fileId)
            UserDefaults.standard.removeObject(forKey: "vadogram.manualTiming." + String(fileId))
            self?.reloadCurrentLyrics()
        })
        let navigation = UINavigationController(rootViewController: editor)
        navigation.overrideUserInterfaceStyle = .dark
        self.present(navigation, animated: true)
    }

    private func reloadCurrentLyrics() {
        guard self.loadedKey != nil else { return }
        self.loadLyrics(title: self.songTitle, artist: self.songArtist, duration: self.status?.duration ?? 0.0)
    }

    @objc private func playPressed() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        self.context.sharedContext.mediaManager.playlistControl(.playback(.togglePlayPause), type: .music)
    }

    @objc private func previousPressed() {
        self.context.sharedContext.mediaManager.playlistControl(.previous, type: .music)
    }

    @objc private func nextPressed() {
        self.context.sharedContext.mediaManager.playlistControl(.next, type: .music)
    }

    @objc private func lyricsPressed() {
        self.lyricsMode = self.view.bounds.width > self.view.bounds.height || !self.lyricsMode
        self.queueMode = false
        self.updateLyricsMode(animated: true)
        DispatchQueue.main.async {
            self.layoutLines()
        }
    }

    // MARK: VGRAM — the queue opens inside the player, like Apple Music (item 191)
    @objc private func queuePressed() {
        self.queueMode = !self.queueMode
        self.queueLoadedFor = nil
        if self.queueMode {
            self.lyricsMode = false
            self.loadQueue()
            self.queueTable.reloadData()
        }
        self.updateLyricsMode(animated: true)
        if self.queueMode {
            DispatchQueue.main.async {
                self.scrollQueueToCurrent(animated: false)
            }
        }
    }

    private func loadQueue() {
        guard let location = self.playlistLocation else {
            self.queueItems = []
            self.queueTable.reloadData()
            return
        }
        let key = "\(location.playlistId)"
        if self.queueLoadedFor == key, !self.queueItems.isEmpty {
            return
        }
        self.queueLoadedFor = key
        self.queueDisposable?.dispose()
        let context = self.context
        var signal: Signal<[EngineRawMessage], NoError> = .single([])
        switch location.effectiveLocation(context: context) {
        case let .custom(messages, _, _, _, _):
            if let current = self.currentMessageId, let queue = PeerMessagesMediaPlaylist.vgCurrentQueue(context: context, current: current) {
                signal = .single(queue)
            } else {
                signal = messages |> take(1) |> map { $0.0 }
            }
        case let .messages(chatLocation, _, _):
            var peerId: EnginePeer.Id?
            var threadId: Int64?
            switch chatLocation {
            case let .peer(id):
                peerId = id
            case let .replyThread(message):
                peerId = message.peerId
                threadId = message.threadId
            case .customChatContents:
                break
            }
            if let peerId {
                signal = context.engine.messages.searchMessages(location: .peer(peerId: peerId, fromId: nil, tags: .music, reactions: nil, threadId: threadId, minDate: nil, maxDate: nil), query: "", state: nil, limit: 300)
                |> map { result, _ -> [EngineRawMessage] in
                    return result.messages
                }
            }
        case let .singleMessage(id):
            signal = context.engine.messages.getMessagesLoadIfNecessary([id])
            |> map { result -> [EngineRawMessage] in
                if case let .result(messages) = result {
                    return messages
                }
                return []
            }
            |> `catch` { _ -> Signal<[EngineRawMessage], NoError> in
                return .single([])
            }
        default:
            break
        }
        self.queueLoading = true
        self.queueDisposable = (signal
        |> deliverOnMainQueue).start(next: { [weak self] messages in
            guard let self else {
                return
            }
            self.queueLoading = false
            var items = messages.filter { message in
                return message.media.contains(where: { $0 is TelegramMediaFile })
            }
            if let current = self.currentMessageId, !items.contains(where: { $0.id == current }) {
                items = []
            }
            self.queueItems = items
            self.queueTable.reloadData()
            self.scrollQueueToCurrent(animated: false)
        })
    }

    private func scrollQueueToCurrent(animated: Bool) {
        guard let current = self.currentMessageId, let index = self.queueItems.firstIndex(where: { $0.id == current }), index < self.queueTable.numberOfRows(inSection: 0) else {
            return
        }
        self.queueTable.scrollToRow(at: IndexPath(row: index, section: 0), at: .top, animated: animated)
    }

    fileprivate func queueTitle(_ message: EngineRawMessage) -> (String, String) {
        for media in message.media {
            if let file = media as? TelegramMediaFile {
                for attribute in file.attributes {
                    if case let .Audio(_, _, title, performer, _) = attribute {
                        let name = (title?.isEmpty == false ? title! : (file.fileName ?? "—"))
                        return (name, performer ?? "")
                    }
                }
                return (file.fileName ?? "—", "")
            }
        }
        return (message.text, "")
    }

    fileprivate var queueCurrentId: EngineMessage.Id? {
        return self.currentMessageId
    }

    fileprivate var queueHeaderText: String {
        return self.ru ? "Очередь" : "Playing next"
    }

    fileprivate var queueHeaderEmptyText: String {
        if self.queueLoading {
            return self.ru ? "Загружаю очередь…" : "Loading the queue…"
        }
        return self.ru ? "Очередь пуста: играет одна песня" : "The queue is empty: one song is playing"
    }

    fileprivate func playQueueItem(_ index: Int) {
        guard index < self.queueItems.count, let location = self.playlistLocation else {
            return
        }
        let message = self.queueItems[index]
        if message.id == self.currentMessageId {
            return
        }
        let newLocation: PeerMessagesPlaylistLocation
        switch location {
        case let .messages(chatLocation, tagMask, _):
            newLocation = .messages(chatLocation: chatLocation, tagMask: tagMask, at: message.id)
        default:
            newLocation = .custom(messages: .single((self.queueItems, Int32(self.queueItems.count), false)), canReorder: false, at: message.id, loadMore: nil, hidePanel: false)
        }
        VGDownloads.restoreIfNeeded(context: self.context, messageIds: ["\(message.id.peerId.toInt64()):\(message.id.namespace):\(message.id.id)"])
        self.context.sharedContext.mediaManager.setPlaylist((self.context, PeerMessagesMediaPlaylist(context: self.context, location: newLocation, chatLocationContextHolder: nil)), type: .music, control: .playback(.play))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @objc private func hapticsPressed() {
        VadoGramSettings.musicBeatHaptics = !VadoGramSettings.musicBeatHaptics
        if VadoGramSettings.musicBeatHaptics {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if let key = self.loadedKey {
                self.loadBeats(fileReference: self.currentFileReference, key: key)
            }
        }
        self.updateHapticsButton()
        self.view.setNeedsLayout()
    }

    private func updateHapticsButton() {
        let on = VadoGramSettings.musicBeatHaptics
        self.hapticsButton.accessibilityLabel = self.ru ? "Вибрация в такт" : "Music haptics"
        self.hapticsButton.accessibilityValue = self.ru ? (on ? "Вкл." : "Выкл.") : (on ? "On" : "Off")
        self.symbolButton(self.hapticsButton, on ? "iphone.radiowaves.left.and.right" : "iphone.slash", size: 18.0)
        self.hapticsButton.tintColor = UIColor(white: 1.0, alpha: on ? 1.0 : 0.65)
        self.hapticsButton.backgroundColor = on ? UIColor(white: 1.0, alpha: 0.18) : .clear
    }

    @objc private func karaokePressed() {
        vgKaraokeEnabled = !vgKaraokeEnabled
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        self.updateKaraokeButton()
    }

    private func updateKaraokeButton() {
        let on = vgKaraokeEnabled
        self.karaokeButton.backgroundColor = UIColor(white: 1.0, alpha: on ? 0.9 : 0.18)
        self.karaokeButton.tintColor = on ? UIColor(white: 0.1, alpha: 1.0) : .white
    }

    @objc private func closePressed() {
        vgKaraokeEnabled = false
        let closeAll = self.closeAll
        self.dismiss(animated: true, completion: {
            closeAll?()
        })
    }

    @objc private func scrubBegan() {
        self.isScrubbing = true
    }

    @objc private func scrubChanged() {
        let duration = self.status?.duration ?? 0.0
        let time = Double(self.progressSlider.value) * duration
        self.elapsedLabel.text = vgFormatTime(time)
        self.remainingLabel.text = "−" + vgFormatTime(max(0.0, duration - time))
    }

    @objc private func scrubEnded() {
        let duration = self.status?.duration ?? 0.0
        if duration > 0.0 {
            self.context.sharedContext.mediaManager.playlistControl(.seek(Double(self.progressSlider.value) * duration), type: .music)
        }
        self.isScrubbing = false
    }

    // Pull the whole screen down to close it, like Apple Music
    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: self.view)
        switch recognizer.state {
        case .changed:
            self.view.transform = CGAffineTransform(translationX: 0.0, y: max(0.0, translation.y))
        case .ended, .cancelled:
            let velocity = recognizer.velocity(in: self.view).y
            if translation.y > 140.0 || velocity > 900.0 {
                self.closePressed()
            } else {
                UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.0, options: [], animations: {
                    self.view.transform = .identity
                })
            }
        default:
            break
        }
    }
}

extension VGPlayerViewController: UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private func updateLyricFade() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.lyricFade.frame = self.lyricsScroll.bounds
        CATransaction.commit()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === self.lyricsScroll { self.updateLyricFade() }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === self.lyricsScroll else { return }
        self.userScrolledAt = CACurrentMediaTime()
        self.setLyricsOnly(true)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === self.lyricsScroll else { return }
        self.userScrolledAt = CACurrentMediaTime()
        self.followLine = true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return true
        }
        let location = pan.location(in: self.view)
        // Not over the lyrics, the progress bar or the volume (those scroll and slide themselves)
        if !self.lyricsScroll.isHidden, self.lyricsScroll.frame.contains(location) {
            return false
        }
        if !self.queueTable.isHidden, self.queueTable.frame.contains(location) {
            return false
        }
        if self.progressSlider.frame.insetBy(dx: 0.0, dy: -12.0).contains(location) || self.volumeView.frame.insetBy(dx: 0.0, dy: -12.0).contains(location) {
            return false
        }
        let velocity = pan.velocity(in: self.view)
        return velocity.y > abs(velocity.x)
    }
}

extension VGPlayerViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.queueItems.count
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let container = UIView()
        let label = UILabel()
        label.font = .systemFont(ofSize: 20.0, weight: .bold)
        label.textColor = .white
        label.text = self.queueItems.isEmpty ? (self.queueHeaderEmptyText) : (self.queueHeaderText)
        label.numberOfLines = 0
        label.frame = CGRect(x: 24.0, y: 6.0, width: tableView.bounds.width - 48.0, height: self.queueItems.isEmpty ? 60.0 : 28.0)
        container.addSubview(label)
        return container
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return self.queueItems.isEmpty ? 76.0 : 40.0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "q", for: indexPath)
        let message = self.queueItems[indexPath.row]
        let (title, artist) = self.queueTitle(message)
        let isCurrent = message.id == self.queueCurrentId
        var content = UIListContentConfiguration.subtitleCell()
        content.text = title
        content.secondaryText = artist.isEmpty ? nil : artist
        content.textProperties.color = .white
        content.textProperties.font = .systemFont(ofSize: 16.0, weight: isCurrent ? .bold : .medium)
        content.textProperties.numberOfLines = 1
        content.secondaryTextProperties.color = UIColor(white: 1.0, alpha: 0.6)
        content.secondaryTextProperties.font = .systemFont(ofSize: 14.0)
        content.image = UIImage(systemName: isCurrent ? "speaker.wave.2.fill" : "music.note")
        content.imageProperties.tintColor = isCurrent ? .white : UIColor(white: 1.0, alpha: 0.5)
        content.imageProperties.reservedLayoutSize = CGSize(width: 28.0, height: 28.0)
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8.0, leading: 24.0, bottom: 8.0, trailing: 24.0)
        cell.contentConfiguration = content
        cell.backgroundColor = isCurrent ? UIColor(white: 1.0, alpha: 0.12) : .clear
        let selected = UIView()
        selected.backgroundColor = UIColor(white: 1.0, alpha: 0.18)
        cell.selectedBackgroundView = selected
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        self.playQueueItem(indexPath.row)
    }
}

private final class VGPlayerLinkTarget: NSObject {
    private weak var target: VGPlayerViewController?

    init(_ target: VGPlayerViewController) {
        self.target = target
    }

    @objc func step() {
        self.target?.step()
    }
}

private func vgFormatTime(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    return String(format: "%d:%02d", total / 60, total % 60)
}

func vgAverageColor(_ image: UIImage, rect: CGRect) -> UIColor? {
    guard let cgImage = image.cgImage else {
        return nil
    }
    let width = CGFloat(cgImage.width)
    let height = CGFloat(cgImage.height)
    guard let cropped = cgImage.cropping(to: CGRect(x: rect.minX * width, y: rect.minY * height, width: rect.width * width, height: rect.height * height)) else {
        return nil
    }
    var pixel = [UInt8](repeating: 0, count: 4)
    guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    context.interpolationQuality = .medium
    context.draw(cropped, in: CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0))
    return UIColor(red: CGFloat(pixel[0]) / 255.0, green: CGFloat(pixel[1]) / 255.0, blue: CGFloat(pixel[2]) / 255.0, alpha: 1.0)
}

/// A thin rounded bar for the volume slider.
private func vgTrackImage(_ color: UIColor) -> UIImage {
    let image = UIGraphicsImageRenderer(size: CGSize(width: 8.0, height: 6.0)).image { context in
        color.setFill()
        UIBezierPath(roundedRect: CGRect(x: 0.0, y: 0.0, width: 8.0, height: 6.0), cornerRadius: 3.0).fill()
    }
    return image.resizableImage(withCapInsets: UIEdgeInsets(top: 0.0, left: 3.0, bottom: 0.0, right: 3.0))
}

/// MARK: VGRAM — the playback bar like Apple Music's (item 223): a thin line with no knob; under the finger it grows
/// thicker and a little wider, and the finger moves the position from wherever it touches down.
final class VGMediaSlider: UIControl {
    var value: Float = 0.0 {
        didSet {
            self.setNeedsLayout()
        }
    }
    private let track = UIView()
    private let fill = UIView()
    private var startValue: Float = 0.0
    private var startX: CGFloat = 0.0
    private var expanded = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.track.isUserInteractionEnabled = false
        self.track.backgroundColor = UIColor(white: 1.0, alpha: 0.25)
        self.track.clipsToBounds = true
        self.fill.backgroundColor = VGQuartz.tint(VGQuartz.color, dark:true)
        self.track.addSubview(self.fill)
        self.addSubview(self.track)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height: CGFloat = self.expanded ? 12.0 : 6.0
        let inset: CGFloat = self.expanded ? -6.0 : 0.0
        let width = self.bounds.width - inset * 2.0
        self.track.frame = CGRect(x: inset, y: (self.bounds.height - height) / 2.0, width: width, height: height)
        self.track.layer.cornerRadius = height / 2.0
        self.fill.frame = CGRect(x: 0.0, y: 0.0, width: width * CGFloat(max(0.0, min(1.0, self.value))), height: height)
    }

    private func setExpanded(_ expanded: Bool) {
        guard self.expanded != expanded else {
            return
        }
        self.expanded = expanded
        UIView.animate(withDuration: 0.25, delay: 0.0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.0, options: [.allowUserInteraction, .beginFromCurrentState], animations: {
            self.layoutIfNeeded()
            self.fill.backgroundColor = VGQuartz.tint(VGQuartz.color, dark:true).withAlphaComponent(expanded ? 1 : 0.85)
        })
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return self.bounds.insetBy(dx: -8.0, dy: -14.0).contains(point)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        self.startValue = self.value
        self.startX = touch.location(in: self).x
        self.setExpanded(true)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let width = max(1.0, self.bounds.width)
        let delta = Float((touch.location(in: self).x - self.startX) / width)
        self.value = max(0.0, min(1.0, self.startValue + delta))
        self.sendActions(for: .valueChanged)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        self.setExpanded(false)
    }

    override func cancelTracking(with event: UIEvent?) {
        self.setExpanded(false)
    }
}

/// The cover shrunk to a few pixels and stretched back: a soft, blurred backdrop that costs nothing to show.
private func vgSoftBackdrop(_ image: UIImage) -> UIImage? {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    format.opaque = true
    let tiny = UIGraphicsImageRenderer(size: CGSize(width: 12.0, height: 12.0), format: format).image { context in
        context.cgContext.interpolationQuality = .medium
        image.draw(in: CGRect(x: 0.0, y: 0.0, width: 12.0, height: 12.0))
    }
    return UIGraphicsImageRenderer(size: CGSize(width: 160.0, height: 160.0), format: format).image { context in
        context.cgContext.interpolationQuality = .high
        tiny.draw(in: CGRect(x: 0.0, y: 0.0, width: 160.0, height: 160.0))
    }
}

func vgLyricsEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.lyrics") as? Bool) ?? true
}

func vgPresentLyrics(context: AccountContext, closeAll: (() -> Void)? = nil) {
    let controller = VGPlayerViewController(context: context)
    controller.closeAll = closeAll
    vgTopViewController()?.present(controller, animated: true)
}

// MARK: VGRAM — the user's own lyrics, kept per song file in the app's own folder (not a cache), item 220
enum VGUserLyrics {
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = base.appendingPathComponent("VGRAM My Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load(fileId: Int64) -> [VGLyricsLine]? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("\(fileId).json")) else {
            return nil
        }
        return try? JSONDecoder().decode([VGLyricsLine].self, from: data)
    }

    static func save(_ lines: [VGLyricsLine], fileId: Int64) {
        guard let data = try? JSONEncoder().encode(lines) else {
            return
        }
        if (try? data.write(to: folder.appendingPathComponent("\(fileId).json"), options: .atomic)) != nil {
            NotificationCenter.default.post(name: vgLiveLyricsSourceChanged, object: VGRAMLiveLyricsSource(fileId: fileId, accountId: nil))
        }
    }

    static func remove(fileId: Int64) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(fileId).json"))
        NotificationCenter.default.post(name: vgLiveLyricsSourceChanged, object: VGRAMLiveLyricsSource(fileId: fileId, accountId: nil))
    }
}

/// A plain editor for the song's words: one line of the song per line.
private final class VGLyricsEditorController: UIViewController {
    private let textView = UITextView()
    private let initialText: String
    private let ru: Bool
    private let canDelete: Bool
    private let save: (String) -> Void
    private let delete: () -> Void

    init(text: String, ru: Bool, canDelete: Bool, save: @escaping (String) -> Void, delete: @escaping () -> Void) {
        self.initialText = text
        self.ru = ru
        self.canDelete = canDelete
        self.save = save
        self.delete = delete
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.title = self.ru ? "Свой текст песни" : "My own lyrics"
        self.view.backgroundColor = .systemBackground
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(self.cancelPressed))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.ru ? "Сохранить" : "Save", style: .done, target: self, action: #selector(self.savePressed))
        if self.canDelete {
            self.toolbarItems = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), UIBarButtonItem(title: self.ru ? "Удалить свой текст" : "Delete my lyrics", style: .plain, target: self, action: #selector(self.deletePressed)), UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)]
            self.navigationController?.isToolbarHidden = false
        }
        self.textView.text = self.initialText
        self.textView.font = .systemFont(ofSize: 17.0)
        self.textView.alwaysBounceVertical = true
        self.textView.keyboardDismissMode = .interactive
        self.textView.textContainerInset = UIEdgeInsets(top: 16.0, left: 12.0, bottom: 16.0, right: 12.0)
        self.textView.frame = self.view.bounds
        self.textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(self.textView)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.textView.becomeFirstResponder()
    }

    @objc private func cancelPressed() {
        self.dismiss(animated: true)
    }

    @objc private func savePressed() {
        let text = self.textView.text ?? ""
        self.dismiss(animated: true, completion: { [save] in
            save(text)
        })
    }

    @objc private func deletePressed() {
        self.dismiss(animated: true, completion: { [delete] in
            delete()
        })
    }
}

/// MARK: VGRAM — languages for translating lyrics and voice messages (items 319, voice translation)
let vgLyricsTranslateLanguages: [(code: String, ru: String, en: String)] = [
    ("ru", "Русский", "Russian"), ("en", "Английский", "English"), ("uk", "Украинский", "Ukrainian"), ("be", "Белорусский", "Belarusian"),
    ("kk", "Казахский", "Kazakh"), ("de", "Немецкий", "German"), ("fr", "Французский", "French"), ("es", "Испанский", "Spanish"),
    ("it", "Итальянский", "Italian"), ("pt", "Португальский", "Portuguese"), ("pl", "Польский", "Polish"), ("tr", "Турецкий", "Turkish"),
    ("ar", "Арабский", "Arabic"), ("zh", "Китайский", "Chinese"), ("ja", "Японский", "Japanese"), ("ko", "Корейский", "Korean")
]

private final class VGFrequencyStrip: UIView {
    var values: [CGFloat] = []
    func push(bass:Float,level:Float,flux:Float) {
        let low = max(0,min(1,(bass+65)/55))
        let full = max(0,min(1,(level+65)/55))
        values.append(CGFloat(0.5*low + 0.4*full + 0.1*min(1,max(0,flux))))
        if values.count > 22 { values.removeFirst() }
        setNeedsDisplay()
    }
    override func draw(_ rect:CGRect) {
        UIColor.white.withAlphaComponent(0.8).setFill()
        for (i,v) in values.enumerated() {
            let h = max(1,bounds.height*v)
            UIBezierPath(roundedRect:CGRect(x:CGFloat(i)*4,y:(bounds.height-h)/2,width:2.4,height:h),cornerRadius:1.2).fill()
        }
    }
}
