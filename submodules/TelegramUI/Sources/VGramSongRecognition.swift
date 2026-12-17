// MARK: VGRAM — item 258: when no lyrics are found, the words are heard from the song itself on the phone, with
// Telegram's own on-device speech recognition (TinyASR, the one that turns voice messages into text, with TinyLID for
// the language). Nothing leaves the phone. Lines get the times of their words, so they light up as the song plays.
// Singing over music is harder to hear than speech, so the words may be inexact; the player says they were recognised.
import Foundation
import AVFoundation
import Accelerate
import SwiftSignalKit
import AccountContext
import ChatInputDictation
import ChatInputDictationEngine

/// The song's sound as 16 kHz mono samples (what the recognizer takes), at most `maxDuration` seconds.
private func vgReadSongSamples(path: String, maxDuration: Double) -> [Float]? {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else {
        return nil
    }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 16000.0,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: true
    ])
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else {
        return nil
    }
    reader.add(output)
    guard reader.startReading() else {
        return nil
    }
    let maxCount = Int(maxDuration * 16000.0)
    var samples: [Float] = []
    while samples.count < maxCount, let sampleBuffer = output.copyNextSampleBuffer() {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            continue
        }
        let length = CMBlockBufferGetDataLength(blockBuffer)
        let count = length / MemoryLayout<Float>.size
        if count == 0 {
            continue
        }
        var chunk = [Float](repeating: 0.0, count: count)
        let status = chunk.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let base = buffer.baseAddress else {
                return -1
            }
            return CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: base)
        }
        if status == noErr {
            samples.append(contentsOf: chunk.prefix(maxCount - samples.count))
        }
    }
    reader.cancelReading()
    return samples
}

struct VGHeardWord {
    var text: String
    var start: Double
    var end: Double
}

/// Words into lines: a new line after a pause, after an end of sentence, or when a line gets long.
private func vgLinesFromWords(_ words: [VGHeardWord]) -> [VGLyricsLine] {
    var lines: [VGLyricsLine] = []
    var current: [VGHeardWord] = []
    func flush() {
        guard let first = current.first else {
            return
        }
        let text = current.map { $0.text }.joined(separator: " ")
        lines.append(VGLyricsLine(time: first.start, text: text, words: current.map {
            VGLyricsWord(text: $0.text, time: $0.start, end: $0.end)
        }))
        current = []
    }
    for word in words {
        if let last = current.last, word.start - last.end > 0.7 || current.count >= 8 {
            flush()
        }
        current.append(word)
        if let mark = word.text.last, ".!?…".contains(mark) {
            flush()
        }
    }
    flush()
    return lines
}

/// One recognition of a song file at a time; a newer song cancels the older one.
final class VGSongRecognition {
    private static var current: VGSongRecognition?

    private let context: AccountContext
    private let path: String
    private let status: (String) -> Void
    private let wordsHandler: ([VGHeardWord]) -> Void
    // MARK: VGRAM — the words heard so far, after each part of the song, so the karaoke fill gets word times early
    private var partialHandler: (([VGHeardWord]) -> Void)?
    private let maxDuration: Double
    private let ru: Bool
    private var transcription: ChatInputDictationMessageTranscription?
    private var isCancelled = false
    private var heard: [VGHeardWord] = []
    private var windows: [(start: Double, samples: [Float])] = []
    // MARK: VGRAM — the second ear: the song's own sound in the voice's band, to put the heard words exactly where
    // they are sung and held
    private var features: VGVocalFeatures?
    private var holdsModels = false

    // Shorter parts: the first words are ready sooner (the karaoke fill is timed part by part)
    private static let windowLength: Double = 45.0
    static let defaultMaxDuration: Double = 600.0

    static var isSupported: Bool {
        return DictationDeviceCapability.supportsTinyASR
    }

    /// Starts recognising; returns the cancel. The heard words become lines.
    static func start(context: AccountContext, path: String, ru: Bool, status: @escaping (String) -> Void, completion: @escaping ([VGLyricsLine]) -> Void) -> () -> Void {
        return self.start(context: context, path: path, ru: ru, maxDuration: VGSongRecognition.defaultMaxDuration, status: status, words: { heard in
            let lines = vgLinesFromWords(heard)
            completion(lines.count >= 2 ? lines : [])
        })
    }

    /// Starts recognising the first `maxDuration` seconds; `words` gets every heard word with its time (item 264).
    static func start(context: AccountContext, path: String, ru: Bool, maxDuration: Double, status: @escaping (String) -> Void, partial: (([VGHeardWord]) -> Void)? = nil, words: @escaping ([VGHeardWord]) -> Void) -> () -> Void {
        self.current?.cancel()
        let job = VGSongRecognition(context: context, path: path, ru: ru, maxDuration: maxDuration, status: status, words: words)
        job.partialHandler = partial
        self.current = job
        job.run()
        return { [weak job] in
            job?.cancel()
        }
    }

    private init(context: AccountContext, path: String, ru: Bool, maxDuration: Double, status: @escaping (String) -> Void, words: @escaping ([VGHeardWord]) -> Void) {
        self.context = context
        self.path = path
        self.ru = ru
        self.maxDuration = maxDuration
        self.status = status
        self.wordsHandler = words
    }

    func cancel() {
        self.isCancelled = true
        self.transcription?.transcriber.cancel()
        self.transcription?.cancelPreparation()
        self.transcription = nil
        self.releaseModels()
        if VGSongRecognition.current === self {
            VGSongRecognition.current = nil
        }
    }

    /// The models stay loaded between the song's parts, as for story captions, and are let go after.
    private func releaseModels() {
        if self.holdsModels {
            self.holdsModels = false
            ChatInputDictationModels.releaseStoryModelsWhenIdle()
        }
    }

    private func run() {
        self.status(self.ru ? "Текст не нашёлся. Слушаю песню на телефоне…" : "No lyrics found. Listening to the song on the phone…")
        ChatInputDictationModels.holdModelsForStory()
        self.holdsModels = true
        let path = self.path
        let maxDuration = self.maxDuration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let samples = vgReadSongSamples(path: path, maxDuration: maxDuration) ?? []
            let features = VGVocalFeatures.make(samples: samples)
            DispatchQueue.main.async {
                guard let self, !self.isCancelled else {
                    return
                }
                self.features = features
                let windowCount = Int(VGSongRecognition.windowLength * 16000.0)
                var offset = 0
                while offset < samples.count {
                    let end = min(samples.count, offset + windowCount)
                    self.windows.append((start: Double(offset) / 16000.0, samples: Array(samples[offset ..< end])))
                    offset = end
                }
                self.next(index: 0)
            }
        }
    }

    private func next(index: Int) {
        guard !self.isCancelled else {
            return
        }
        guard index < self.windows.count else {
            self.finish()
            return
        }
        let window = self.windows[index]
        let total = self.windows.count
        let transcription = ChatInputDictationModels.makeMessageTranscriber(context: self.context, log: { _ in })
        self.transcription = transcription
        let ru = self.ru
        self.status(ru ? "Распознаю слова песни… \(index + 1) из \(total)" : "Recognising the words… \(index + 1) of \(total)")
        transcription.transcriber.transcribe(window.samples, callbackQueue: DispatchQueue.main, downloadProgress: { [weak self] value in
            guard let self, !self.isCancelled, let value else {
                return
            }
            self.status(ru ? "Загружаю модель распознавания… \(Int((value * 100.0).rounded()))%" : "Downloading the recognition model… \(Int((value * 100.0).rounded()))%")
        }, update: { _ in
        }, completion: { [weak self] outcome in
            guard let self, !self.isCancelled else {
                return
            }
            self.transcription = nil
            if case let .transcribed(_, _, words) = outcome {
                for word in words {
                    if word.joinsPrevious, var last = self.heard.last {
                        last.text += word.text
                        last.end = max(last.end, word.end + window.start)
                        self.heard[self.heard.count - 1] = last
                    } else {
                        let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty {
                            self.heard.append(VGHeardWord(text: text, start: word.start + window.start, end: max(word.start, word.end) + window.start))
                        }
                    }
                }
            }
            if index + 1 < self.windows.count {
                self.partialHandler?(vgRefineHeardWords(self.heard, features: self.features))
            }
            self.next(index: index + 1)
        })
    }

    private func finish() {
        self.releaseModels()
        if VGSongRecognition.current === self {
            VGSongRecognition.current = nil
        }
        self.wordsHandler(vgRefineHeardWords(self.heard, features: self.features))
    }
}

// MARK: VGRAM — items 264 and 266: found or own lyrics fitted to what the phone hears in the song.

/// A word for comparing: lower case, letters and digits only, ё read as е.
private func vgEarKey(_ text: String) -> String {
    return String(text.lowercased().replacingOccurrences(of: "ё", with: "е").filter { $0.isLetter || $0.isNumber })
}

private func vgLineKeys(_ line: VGLyricsLine) -> [String] {
    let words = line.words.isEmpty ? line.text.split(separator: " ").map(String.init) : line.words.map { $0.text }
    return words.map(vgEarKey).filter { !$0.isEmpty }
}

/// How far the lyrics' times are from the singing (seconds to add to them), or nil when too few lines were heard.
/// Each line's first two words are looked for among the heard words near its time; the shift most lines agree on wins.
func vgLyricsOffsetByEar(lines: [VGLyricsLine], heard: [VGHeardWord]) -> Double? {
    let keys = heard.map { vgEarKey($0.text) }
    var deltas: [Double] = []
    for line in lines {
        guard let lineTime = line.time else {
            continue
        }
        let words = vgLineKeys(line)
        guard let first = words.first, words.count >= 2, words.prefix(2).joined().count >= 5 else { continue }
        var possible:[Double] = []
        for (i,key) in keys.enumerated() where key == first {
            let delta = heard[i].start - (line.words.first?.time ?? lineTime)
            guard abs(delta) <= 30, i+1 < keys.count, keys[i+1] == words[1] else { continue }
            if words.count > 2 && (i+2 >= keys.count || keys[i+2] != words[2]) { continue }
            possible.append(delta)
        }
        // A repeated chorus is not several independent votes for a global shift.
        if possible.count == 1, let delta = possible.first { deltas.append(delta) }
    }
    guard deltas.count >= 3 else {
        return nil
    }
    // The shift most matches agree on (within half a second)
    var bestCluster: [Double] = []
    for delta in deltas {
        let cluster = deltas.filter { abs($0 - delta) <= 0.5 }
        if cluster.count > bestCluster.count || (cluster.count == bestCluster.count && abs(delta) < abs(bestCluster.first ?? .infinity)) {
            bestCluster = cluster
        }
    }
    guard bestCluster.count >= 3 else {
        return nil
    }
    let sorted = bestCluster.sorted()
    let median = sorted[sorted.count / 2]
    return abs(median) < 0.05 ? 0.0 : median
}

/// Global, monotone word alignment. A missed verse must not leave the
/// cursor stuck before the next chorus. Two score rows and byte backpointers
/// bound memory, including for pasted transcripts that are not song lyrics.
func vgTimeLinesByEar(lines: [VGLyricsLine], heard: [VGHeardWord]) -> [VGLyricsLine]? {
    let rows = lines.map(vgLineKeys)
    let source = rows.flatMap { $0 }
    let keys = heard.map { vgEarKey($0.text) }
    let n = source.count, m = keys.count
    guard n > 0, m > 0, n <= 6000, m <= 6000, n * m <= 4000000 else { return nil }
    var direction = [UInt8](repeating: 0, count: n * m)
    var prev = [Int](repeating: 0, count: m + 1)
    var curr = prev
    var weights: [String:Int] = [:]
    for word in source { weights[word] = min(7, word.count) }
    for i in 0..<n {
        let word = source[i]
        let weight = weights[word] ?? 1
        for j in 0..<m {
            let k = i * m + j
            let skip = max(prev[j+1], curr[j])
            if word == keys[j] {
                let contiguous = i > 0 && j > 0 && direction[k-m-1] == 2
                let score = prev[j] + weight + (contiguous ? 3 : 0)
                if score > skip {
                    curr[j+1] = score
                    direction[k] = 2
                    continue
                }
            }
            curr[j+1] = skip
            direction[k] = prev[j+1] >= curr[j] ? 1 : 0
        }
        swap(&prev, &curr)
    }
    var hits = [Int](repeating: -1, count:n)
    var x = n, y = m
    while x > 0 && y > 0 {
        switch direction[(x-1)*m+y-1] {
        case 2: hits[x-1] = y-1; x -= 1; y -= 1
        case 1: x -= 1
        default: y -= 1
        }
    }
    var known: [(Int, Double)] = []
    var mass: [Double] = [0]
    var cursor = 0
    for (index, row) in rows.enumerated() {
        mass.append(mass[index] + Double(max(2, row.count)))
        defer { cursor += row.count }
        let indices = row.indices.filter { hits[cursor+$0] >= 0 }
        guard let first = indices.first, let last = indices.last,
              indices.count >= 2 || (row.count <= 3 && row[first].count >= 4) else { continue }
        let begin = heard[hits[cursor+first]].start
        let span = heard[hits[cursor+last]].start - begin
        guard span >= 0, span <= max(4, Double(last - first) * 1.8) else { continue }
        let pace = last > first ? min(0.72, max(0.13, span / Double(last - first))) : 0.34
        let estimate = max(0, begin - min(1.8, pace * Double(first)))
        if let prior = known.last, estimate <= prior.1 { continue }
        known.append((index, estimate))
    }
    let wordy = rows.filter { !$0.isEmpty }.count
    guard known.count >= min(2,wordy), Double(known.count) >= Double(wordy) * 0.22,
          let first = known.first, let lastAnchor = known.last else { return nil }
    let rate = min(0.80, max(0.16, (lastAnchor.1 - first.1) / max(1, mass[lastAnchor.0] - mass[first.0])))
    var result: [VGLyricsLine] = []
    var right = 0
    for (index, line) in lines.enumerated() {
        while right < known.count && known[right].0 < index { right += 1 }
        let time: Double
        if right == 0 {
            time = max(0, first.1 - rate * (mass[first.0] - mass[index]))
        } else if right == known.count {
            time = lastAnchor.1 + rate * (mass[index] - mass[lastAnchor.0])
        } else {
            let a = known[right-1], b = known[right]
            let fraction = (mass[index] - mass[a.0]) / (mass[b.0] - mass[a.0])
            time = a.1 + fraction * (b.1 - a.1)
        }
        result.append(VGLyricsLine(time: time, text: line.text, words: line.words))
    }
    // Times only go forward
    var last = 0.0
    for i in 0 ..< result.count {
        if let time = result[i].time {
            let fixed = max(time, last)
            if fixed != time {
                result[i] = VGLyricsLine(time: fixed, text: result[i].text, words: result[i].words)
            }
            last = fixed
        }
    }
    return result
}

/// MARK: VGRAM — item 275: when the singing can't be heard well enough to place the lines (or the phone has no on-device
/// recognition), the lines are still laid out in time, so they light up and scroll by themselves: between the first and
/// the last sung moment (or most of the song), each line gets a share of the time by its length. Lines that were heard
/// keep their own times and the rest are spread between them.
func vgTimeLinesEvenly(lines: [VGLyricsLine], duration: Double, heard: [VGHeardWord] = []) -> [VGLyricsLine] {
    guard !lines.isEmpty, duration > 10.0 else {
        return lines
    }
    var start = duration * 0.07
    var end = duration * 0.94
    if let first = heard.first?.start, let last = heard.last?.end, last - first > duration * 0.3 {
        start = max(0.0, first - 0.3)
        end = min(duration, last + 0.5)
    }
    let weights = lines.map { max(4.0, Double($0.text.count)) + 6.0 }
    let total = weights.reduce(0.0, +)
    var result: [VGLyricsLine] = []
    var time = start
    for (index, line) in lines.enumerated() {
        let words = line.words.isEmpty ? line.text.split(separator: " ").map { VGLyricsWord(text: String($0), time: nil) } : line.words.map { VGLyricsWord(text: $0.text, time: nil) }
        result.append(VGLyricsLine(time: time, text: line.text, words: words))
        time += (end - start) * weights[index] / total
    }
    return result
}


// MARK: VGRAM — the karaoke fill by words: lyrics that have times only for their lines get a time for every word, from
// the words heard in the song. Within each line, its words are matched in order to the heard words between this line
// and the next (a word matches when it is the same, one starts the other, or they differ by a letter); a matched word
// takes the heard word's start and end, so a long held word keeps its fill as long as it is sung. Words not heard are
// spread between their heard neighbours by their length.

/// Whether these timed lyrics lack word times (most lines have no word of their own time).
func vgLyricsNeedWordTimes(_ lines: [VGLyricsLine]) -> Bool {
    let sung = lines.filter { $0.time != nil && $0.text != "•••" && vgLineKeys($0).count > 1 }
    guard !sung.isEmpty else {
        return false
    }
    let timed = sung.filter { line in line.words.contains(where: { $0.end != nil || ($0.time != nil && $0.time != line.time) }) }
    return Double(timed.count) < Double(sung.count) * 0.5
}

private func vgEarDistance(_ a: [Character], _ b: [Character]) -> Int {
    if a.isEmpty {
        return b.count
    }
    if b.isEmpty {
        return a.count
    }
    var previous = Array(0 ... b.count)
    var current = Array(repeating: 0, count: b.count + 1)
    for i in 1 ... a.count {
        current[0] = i
        for j in 1 ... b.count {
            current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
        }
        swap(&previous, &current)
    }
    return previous[b.count]
}

private func vgEarSame(_ a: String, _ b: String) -> Bool {
    if a.isEmpty || b.isEmpty {
        return false
    }
    if a == b {
        return true
    }
    if min(a.count, b.count) >= 3 && (a.hasPrefix(b) || b.hasPrefix(a)) {
        return true
    }
    if min(a.count, b.count) >= 4 && abs(a.count - b.count) <= 1 {
        return vgEarDistance(Array(a), Array(b)) <= 1
    }
    return false
}

func vgTimeWordsByEar(lines: [VGLyricsLine], heard: [VGHeardWord], offset: Double, minimumShare: Double = 0.3) -> [VGLyricsLine]? {
    // The heard words in the lyrics' own time
    let shifted = heard.map { VGHeardWord(text: $0.text, start: $0.start - offset, end: $0.end - offset) }
    let heardKeys = shifted.map { vgEarKey($0.text) }
    var result: [VGLyricsLine] = []
    var timedLines = 0
    var wordyLines = 0
    var used = 0
    for (index, line) in lines.enumerated() {
        guard let lineStart = line.time else {
            result.append(line)
            continue
        }
        let texts = line.text.split(separator: " ").map(String.init)
        let keys = texts.map(vgEarKey)
        if keys.filter({ !$0.isEmpty }).count < 1 || line.text == "•••" {
            result.append(line)
            continue
        }
        wordyLines += 1
        var nextStart = lineStart + 8.0
        if let next = lines[(index + 1)...].first(where: { $0.time != nil })?.time {
            nextStart = max(lineStart + 0.5, next)
        }
        // The heard words of this line: from a little before it starts to a little before the next line
        var candidates: [Int] = []
        var h = used
        while h < shifted.count && shifted[h].start < lineStart - 1.0 {
            h += 1
        }
        while h < shifted.count && shifted[h].start < nextStart - 0.15 {
            candidates.append(h)
            h += 1
        }
        // Longest in-order matching of the line's words to the heard ones
        let n = keys.count
        let m = candidates.count
        var table = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    if vgEarSame(keys[i], heardKeys[candidates[j]]) {
                        table[i][j] = table[i + 1][j + 1] + 1
                    } else {
                        table[i][j] = max(table[i + 1][j], table[i][j + 1])
                    }
                }
            }
        }
        var matches: [Int: Int] = [:]
        var i = 0
        var j = 0
        while i < n && j < m {
            if vgEarSame(keys[i], heardKeys[candidates[j]]) && table[i][j] == table[i + 1][j + 1] + 1 {
                matches[i] = candidates[j]
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        let sungWords = keys.filter { !$0.isEmpty }.count
        guard matches.count >= 2 || (sungWords == 1 && (keys.first?.count ?? 0) >= 5) else {
            result.append(line)
            continue
        }
        if let lastHeard = matches.values.max() {
            used = lastHeard + 1
        }
        timedLines += 1
        // Starts and ends: heard words as heard, the rest spread between their neighbours by length
        var starts: [Double?] = Array(repeating: nil, count: n)
        var ends: [Double?] = Array(repeating: nil, count: n)
        for (wordIndex, heardIndex) in matches {
            starts[wordIndex] = shifted[heardIndex].start
            ends[wordIndex] = max(shifted[heardIndex].start + 0.12, shifted[heardIndex].end)
        }
        var k = 0
        while k < n {
            if starts[k] != nil {
                k += 1
                continue
            }
            var e = k
            while e < n && starts[e] == nil {
                e += 1
            }
            // Words k ..< e were not heard
            let from = k > 0 ? (ends[k - 1] ?? lineStart) : min(lineStart, starts[e < n ? e : k] ?? lineStart)
            let letters = texts[k ..< e].reduce(0) { $0 + $1.count + 1 }
            let to: Double
            if e < n, let nextWord = starts[e] {
                to = max(from, nextWord)
            } else {
                to = max(from, min(nextStart - 0.1, from + 0.3 + Double(letters) * 0.085))
            }
            var acc = 0
            for w in k ..< e {
                let wordLetters = texts[w].count + 1
                let start = from + (to - from) * Double(acc) / Double(max(1, letters))
                acc += wordLetters
                let end = from + (to - from) * Double(acc) / Double(max(1, letters))
                starts[w] = start
                ends[w] = max(start + 0.1, end)
            }
            k = e
        }
        // Times only go forward, and no word ends after the next one starts
        var words: [VGLyricsWord] = []
        var last = min(lineStart, starts[0] ?? lineStart)
        for w in 0 ..< n {
            let start = max(last, starts[w] ?? last)
            var end = max(start + 0.1, ends[w] ?? start + 0.3)
            if w + 1 < n, let nextWordStart = starts[w + 1], nextWordStart > start {
                end = min(end, max(start + 0.1, nextWordStart))
            }
            words.append(VGLyricsWord(text: texts[w], time: start, end: end))
            last = start
        }
        // A reliable first word can precede the line timestamp (e.g. a pickup).
        let previousStart = result.last?.time ?? 0.0
        let onset = matches[0] != nil ? (words.first?.time ?? lineStart) : lineStart
        let adjusted = min(nextStart - 0.05, max(previousStart, onset))
        result.append(VGLyricsLine(time: adjusted, text: line.text, words: words))
    }
    guard wordyLines > 0, timedLines > 0, Double(timedLines) >= Double(wordyLines) * minimumShare else {
        return nil
    }
    return result
}


// MARK: VGRAM — two ears for the karaoke fill. The first (TinyASR) hears which words are sung; it gives each word a
// little late and cuts held notes short. The second listens to the sound itself in the voice's band (300–3400 Hz,
// 10 ms steps): where a sung sound starts (a rise across the band) and where the voice drops away. The words heard by
// the first are moved to the starts the second hears, and each is held until the voice drops or the next word starts.

struct VGVocalFeatures {
    static let step: Double = 0.01
    /// Loudness in the voice's band, dB, slightly smoothed
    let energy: [Float]
    /// How sharply a sound starts at each step, relative to the second around it (1 is average)
    let onset: [Float]
    /// The clear starts: steps where `onset` peaks
    let peaks: [(time: Double, strength: Float)]

    static func make(samples: [Float]) -> VGVocalFeatures? {
        let n = 1024
        let hop = 160
        guard samples.count > n * 4 else {
            return nil
        }
        let log2n = vDSP_Length(10)
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            return nil
        }
        defer {
            vDSP_destroy_fftsetup(setup)
        }
        var window = [Float](repeating: 0.0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        // 15.625 Hz a bin: 300 Hz to 3400 Hz
        let lowBin = 19
        let highBin = 218
        let bandCount = highBin - lowBin + 1
        let frameCount = (samples.count - n) / hop + 1
        var rawEnergy = [Float](repeating: -120.0, count: frameCount)
        var flux = [Float](repeating: 0.0, count: frameCount)
        var previous = [Float](repeating: 0.0, count: bandCount)
        var frame = [Float](repeating: 0.0, count: n)
        var real = [Float](repeating: 0.0, count: n / 2)
        var imag = [Float](repeating: 0.0, count: n / 2)
        var mags = [Float](repeating: 0.0, count: n / 2)
        samples.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else {
                return
            }
            for f in 0 ..< frameCount {
                vDSP_vmul(base + f * hop, 1, window, 1, &frame, 1, vDSP_Length(n))
                real.withUnsafeMutableBufferPointer { realPointer in
                    imag.withUnsafeMutableBufferPointer { imagPointer in
                        var split = DSPSplitComplex(realp: realPointer.baseAddress!, imagp: imagPointer.baseAddress!)
                        frame.withUnsafeBufferPointer { framePointer in
                            framePointer.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { complexPointer in
                                vDSP_ctoz(complexPointer, 2, &split, 1, vDSP_Length(n / 2))
                            }
                        }
                        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                        mags.withUnsafeMutableBufferPointer { magsPointer in
                            vDSP_zvmags(&split, 1, magsPointer.baseAddress!, 1, vDSP_Length(n / 2))
                        }
                    }
                }
                var sum: Float = 0.0
                var rise: Float = 0.0
                for b in 0 ..< bandCount {
                    let power = mags[lowBin + b]
                    sum += power
                    let level = log1pf(sqrtf(power) * 10.0)
                    let delta = level - previous[b]
                    if delta > 0.0 {
                        rise += delta
                    }
                    previous[b] = level
                }
                rawEnergy[f] = 10.0 * log10f(sum + 1e-9)
                flux[f] = f == 0 ? 0.0 : rise
            }
        }
        // Loudness over 30 ms
        var energy = rawEnergy
        if frameCount > 2 {
            for f in 1 ..< frameCount - 1 {
                energy[f] = (rawEnergy[f - 1] + rawEnergy[f] + rawEnergy[f + 1]) / 3.0
            }
        }
        // Each step's rise against the second around it
        var prefix = [Double](repeating: 0.0, count: frameCount + 1)
        for f in 0 ..< frameCount {
            prefix[f + 1] = prefix[f] + Double(flux[f])
        }
        var onset = [Float](repeating: 0.0, count: frameCount)
        for f in 0 ..< frameCount {
            let from = max(0, f - 50)
            let to = min(frameCount, f + 51)
            let mean = (prefix[to] - prefix[from]) / Double(max(1, to - from))
            onset[f] = mean > 1e-6 ? Float(Double(flux[f]) / mean) : 0.0
        }
        var peaks: [(time: Double, strength: Float)] = []
        for f in 0 ..< frameCount where onset[f] >= 1.4 {
            var isPeak = true
            for g in max(0, f - 4) ... min(frameCount - 1, f + 4) where g != f {
                if flux[g] > flux[f] || (flux[g] == flux[f] && g < f) {
                    isPeak = false
                    break
                }
            }
            if isPeak {
                peaks.append((time: Double(f) * VGVocalFeatures.step, strength: onset[f]))
            }
        }
        return VGVocalFeatures(energy: energy, onset: onset, peaks: peaks)
    }

    func index(_ time: Double) -> Int {
        return max(0, min(self.energy.count - 1, Int((time / VGVocalFeatures.step).rounded())))
    }

    /// The onset strength around a time, softened over ±30 ms
    func onsetNear(_ time: Double) -> Float {
        let center = self.index(time)
        var best: Float = 0.0
        for f in max(0, center - 3) ... min(self.onset.count - 1, center + 3) {
            let weight: Float = 1.0 - Float(abs(f - center)) * 0.12
            best = max(best, self.onset[f] * weight)
        }
        return best
    }

    /// The strongest clear start within `radius` of a time
    func peak(near time: Double, radius: Double) -> (time: Double, strength: Float)? {
        var best: (time: Double, strength: Float)?
        var low = 0
        var high = self.peaks.count
        while low < high {
            let mid = (low + high) / 2
            if self.peaks[mid].time < time - radius {
                low = mid + 1
            } else {
                high = mid
            }
        }
        var i = low
        while i < self.peaks.count && self.peaks[i].time <= time + radius {
            let candidate = self.peaks[i]
            // Nearer starts win a close call
            let score = candidate.strength * Float(1.0 - abs(candidate.time - time) / (radius * 3.0))
            if let current = best {
                let currentScore = current.strength * Float(1.0 - abs(current.time - time) / (radius * 3.0))
                if score > currentScore {
                    best = candidate
                }
            } else {
                best = candidate
            }
            i += 1
        }
        return best
    }

    /// Where the voice drops away after `from`, before `limit`: the first moment from which the band stays 9 dB under
    /// the word's own loudness for 100 ms
    func drop(after start: Double, from: Double, limit: Double) -> Double? {
        let startIndex = self.index(start)
        let refEnd = min(self.energy.count - 1, startIndex + 25)
        guard startIndex <= refEnd else {
            return nil
        }
        var reference: Float = -120.0
        for f in startIndex ... refEnd {
            reference = max(reference, self.energy[f])
        }
        let threshold = reference - 9.0
        var f = self.index(from)
        let last = self.index(limit)
        while f + 10 <= last {
            if self.energy[f] < threshold {
                var stays = true
                for g in f ... f + 10 where self.energy[g] >= threshold {
                    stays = false
                    break
                }
                if stays {
                    return Double(f) * VGVocalFeatures.step
                }
            }
            f += 1
        }
        return nil
    }
}

/// The heard words moved to where they are really sung: the recognizer's delay found over the whole song (the shift at
/// which its words line up best with sound starts), each word set on the nearest clear start, and held until the
/// voice drops or the next word comes.
func vgRefineHeardWords(_ heard: [VGHeardWord], features: VGVocalFeatures?) -> [VGHeardWord] {
    guard let features, heard.count >= 4, !features.peaks.isEmpty else {
        return heard
    }
    // The recognizer's delay: 0 to 0.6 s, where its word starts meet sound starts most
    var bestLag = 0.0
    var bestScore: Float = -1.0
    var scores: [Float] = []
    var lag = 0.0
    while lag <= 0.6001 {
        var score: Float = 0.0
        for word in heard {
            score += min(4.0, features.onsetNear(word.start - lag))
        }
        scores.append(score)
        if score > bestScore {
            bestScore = score
            bestLag = lag
        }
        lag += 0.02
    }
    let meanScore = scores.reduce(0.0, +) / Float(max(1, scores.count))
    if bestScore < meanScore * 1.08 {
        // No clear delay: the words keep the recognizer's own times
        bestLag = 0.0
    }
    var result: [VGHeardWord] = []
    var lastStart = -1.0
    for word in heard {
        let target = word.start - bestLag
        var start = target
        if let peak = features.peak(near: target, radius: 0.12), peak.strength >= 1.6 {
            start = peak.time
        }
        start = max(start, lastStart + 0.05, 0.0)
        lastStart = start
        result.append(VGHeardWord(text: word.text, start: start, end: max(start + 0.12, word.end - bestLag)))
    }
    for i in 0 ..< result.count {
        let start = result[i].start
        let heardEnd = result[i].end
        let next = i + 1 < result.count ? result[i + 1].start : nil
        let limit = min(next ?? (start + 6.0), start + 6.0)
        let searchFrom = max(start + 0.15, heardEnd - 0.15)
        if searchFrom < limit, let drop = features.drop(after: start, from: searchFrom, limit: limit) {
            // The voice dropped: a breath or a pause, the fill waits from here
            result[i].end = max(start + 0.12, drop)
        } else if let next, next - start <= 6.0 {
            // Held to the next word
            result[i].end = max(start + 0.12, next)
        } else {
            result[i].end = max(start + 0.12, min(heardEnd, limit))
        }
        if let next {
            result[i].end = min(result[i].end, max(start + 0.12, next))
        }
    }
    return result
}

// Work in the media timebase. Anchors are independent line openings; ambiguous
// repeats and isolated outliers must not move the rest of a verse.
func vgAlignRecording(_ lines:[VGLyricsLine], heard:[VGHeardWord]) -> [VGLyricsLine]? {
    guard heard.count >= 4, lines.count >= 2 else { return nil }
    let global = vgLyricsOffsetByEar(lines:lines,heard:heard)
    let shift = global ?? 0
    let keys = heard.map { vgEarKey($0.text) }
    var positions:[String:[Int]] = [:]
    for (i,key) in keys.enumerated() where !key.isEmpty { positions[key,default:[]].append(i) }
    var samples:[(x:Double,d:Double)] = []
    for line in lines {
        let words = vgLineKeys(line)
        guard words.count >= 2, let x = line.words.first?.time ?? line.time, x.isFinite else { continue }
        let n = min(3,words.count)
        guard words.prefix(n).joined().count >= 6 else { continue }
        let hits = (positions[words[0]] ?? []).filter { i in
            guard i+n <= keys.count, abs(heard[i].start-x-shift) <= 3.5,
                  heard[i+n-1].start-heard[i].start <= 4.0 else { return false }
            return keys[i..<(i+n)].elementsEqual(words.prefix(n))
        }
        guard hits.count == 1, let i = hits.first else { continue }
        samples.append((x,heard[i].start-x))
    }
    var anchors:[(x:Double,d:Double)] = []
    for (i,sample) in samples.enumerated() {
        let nearby = samples[max(i-2,0)...min(i+2,samples.count-1)].filter { abs($0.x-sample.x) <= 45 }
        let supported = nearby.contains { other in
            let gap = abs(other.x-sample.x)
            return gap >= 0.5 && abs(other.d-sample.d) <= min(1.2,0.22+0.035*gap)
        }
        guard supported else { continue }
        if let last = anchors.last {
            let gap = sample.x-last.x
            guard gap >= 0.5, abs(sample.d-last.d) < 0.30*gap else { continue }
        }
        anchors.append(sample)
    }
    let local = anchors.count >= 3
    func mapTime(_ x:Double) -> Double {
        guard local, let first = anchors.first, let last = anchors.last else { return max(0,x+shift) }
        if x <= first.x { return max(0,x+first.d) }
        if x >= last.x { return max(0,x+last.d) }
        var lo = 0
        var hi = anchors.count-1
        while hi-lo > 1 {
            let m = (lo+hi)/2
            if anchors[m].x <= x { lo = m } else { hi = m }
        }
        let a = anchors[lo]
        let b = anchors[hi]
        let f = (x-a.x)/(b.x-a.x)
        return max(0,x+a.d+f*(b.d-a.d))
    }
    let mapped = lines.map { line -> VGLyricsLine in
        let words = line.words.map { w in VGLyricsWord(text:w.text,time:w.time.map(mapTime),end:w.end.map(mapTime)) }
        return VGLyricsLine(time:line.time.map(mapTime),text:line.text,words:words)
    }
    let estimated = vgTimeWordsByEar(lines:mapped,heard:heard,offset:0,minimumShare:0.15)
    guard local || global != nil || estimated != nil else { return nil }
    guard let estimated else { return mapped }
    var output = mapped
    for i in mapped.indices {
        let line = mapped[i]
        let candidate = estimated[i]
        guard let t = candidate.time, !candidate.words.isEmpty, t.isFinite, t >= 0 else { continue }
        let previous = i > 0 ? (output[i-1].time ?? 0) : 0
        let next = i+1 < mapped.count ? (mapped[i+1].time ?? Double.infinity) : Double.infinity
        guard t >= previous, t < next else { continue }
        let timed = line.words.compactMap { $0.time }
        if timed.count >= 2 && Set(timed).count > 1 {
            // Keep enhanced LRC syllables. Only refine a word if its neighbours
            // uniquely agree, without moving it across another word.
            let source = line.words
            let tokens = source.map { vgEarKey($0.text) }
            var refined = source
            for j in source.indices where j > 0 && j+1 < source.count {
                guard let start = source[j].time, let before = refined[j-1].time, let after = source[j+1].time,
                      !tokens[j].isEmpty else { continue }
                let hits = (positions[tokens[j]] ?? []).filter { h in
                    h > 0 && h+1 < keys.count && keys[h-1] == tokens[j-1] && keys[h+1] == tokens[j+1] && abs(heard[h].start-start) <= 0.42
                }
                guard hits.count == 1, let index = hits.first else { continue }
                let word = heard[index]
                guard word.start > before, word.start < after, word.end > word.start else { continue }
                refined[j] = VGLyricsWord(text:source[j].text,time:word.start,end:min(after,word.end))
            }
            output[i] = VGLyricsLine(time:line.time,text:line.text,words:refined)
        } else if local || global != nil || vgLineKeys(line).count >= 3 {
            output[i] = candidate
        }
    }
    return output
}
