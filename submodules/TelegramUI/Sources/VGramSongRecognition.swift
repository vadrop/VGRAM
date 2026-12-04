// MARK: VGRAM — item 258: when no lyrics are found, the words are heard from the song itself on the phone, with
// Telegram's own on-device speech recognition (TinyASR, the one that turns voice messages into text, with TinyLID for
// the language). Nothing leaves the phone. Lines get the times of their words, so they light up as the song plays.
// Singing over music is harder to hear than speech, so the words may be inexact; the player says they were recognised.
import Foundation
import AVFoundation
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
        lines.append(VGLyricsLine(time: first.start, text: text, words: current.map { VGLyricsWord(text: $0.text, time: $0.start) }))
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
    private let maxDuration: Double
    private let ru: Bool
    private var transcription: ChatInputDictationMessageTranscription?
    private var isCancelled = false
    private var heard: [VGHeardWord] = []
    private var windows: [(start: Double, samples: [Float])] = []
    private var holdsModels = false

    private static let windowLength: Double = 120.0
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
    static func start(context: AccountContext, path: String, ru: Bool, maxDuration: Double, status: @escaping (String) -> Void, words: @escaping ([VGHeardWord]) -> Void) -> () -> Void {
        self.current?.cancel()
        let job = VGSongRecognition(context: context, path: path, ru: ru, maxDuration: maxDuration, status: status, words: words)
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
            DispatchQueue.main.async {
                guard let self, !self.isCancelled else {
                    return
                }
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
            self.next(index: index + 1)
        })
    }

    private func finish() {
        self.releaseModels()
        if VGSongRecognition.current === self {
            VGSongRecognition.current = nil
        }
        self.wordsHandler(self.heard)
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
        guard let first = words.first, first.count >= 2 else {
            continue
        }
        let second = words.count > 1 ? words[1] : nil
        for (i, key) in keys.enumerated() where key == first {
            let delta = heard[i].start - lineTime
            if abs(delta) > 30.0 {
                continue
            }
            if let second, i + 1 < keys.count, keys[i + 1] != second {
                continue
            }
            deltas.append(delta)
        }
    }
    guard deltas.count >= 3 else {
        return nil
    }
    // The shift most matches agree on (within half a second)
    var bestCluster: [Double] = []
    for delta in deltas {
        let cluster = deltas.filter { abs($0 - delta) <= 0.5 }
        if cluster.count > bestCluster.count {
            bestCluster = cluster
        }
    }
    guard bestCluster.count >= 3 else {
        return nil
    }
    let sorted = bestCluster.sorted()
    let median = sorted[sorted.count / 2]
    return abs(median) < 0.3 ? 0.0 : median
}

/// Times for lyrics that have none: each line is found among the heard words, in order; lines in between get times
/// spread between their heard neighbours. Nil when too few lines were heard.
func vgTimeLinesByEar(lines: [VGLyricsLine], heard: [VGHeardWord]) -> [VGLyricsLine]? {
    let keys = heard.map { vgEarKey($0.text) }
    var times: [Double?] = Array(repeating: nil, count: lines.count)
    var cursor = 0
    var matched = 0
    for (index, line) in lines.enumerated() {
        let words = Array(vgLineKeys(line).prefix(4))
        guard !words.isEmpty, cursor < keys.count else {
            continue
        }
        let windowEnd = min(keys.count, cursor + 60)
        var best: (position: Int, score: Int)?
        var position = cursor
        while position < windowEnd {
            if keys[position] == words[0] || (words.count > 1 && position + 1 < keys.count && keys[position + 1] == words[1] && keys[position].count >= 2 && words[0].hasPrefix(String(keys[position].prefix(2)))) {
                var score = 0
                var j = position
                for word in words {
                    if j < keys.count && keys[j] == word {
                        score += 1
                        j += 1
                    } else if j + 1 < keys.count && keys[j + 1] == word {
                        score += 1
                        j += 2
                    }
                }
                let needed = words.count >= 3 ? 2 : (words[0].count >= 4 ? 1 : words.count)
                if score >= needed && (best == nil || score > best!.score) {
                    best = (position, score)
                    if score == words.count {
                        break
                    }
                }
            }
            position += 1
        }
        if let best {
            times[index] = heard[best.position].start
            cursor = best.position + 1
            matched += 1
        }
    }
    let wordy = lines.filter { !vgLineKeys($0).isEmpty }.count
    guard matched >= 2, Double(matched) >= Double(wordy) * 0.25 else {
        return nil
    }
    // Lines not heard: spread between the heard ones around them
    var known: [(Int, Double)] = []
    for (index, time) in times.enumerated() {
        if let time {
            known.append((index, time))
        }
    }
    let spacing = known.count >= 2 ? max(1.5, (known.last!.1 - known.first!.1) / Double(max(1, known.last!.0 - known.first!.0))) : 3.0
    var result: [VGLyricsLine] = []
    for (index, line) in lines.enumerated() {
        var time = times[index]
        if time == nil {
            let before = known.last(where: { $0.0 < index })
            let after = known.first(where: { $0.0 > index })
            if let before, let after {
                time = before.1 + (after.1 - before.1) * Double(index - before.0) / Double(after.0 - before.0)
            } else if let before {
                time = before.1 + spacing * Double(index - before.0)
            } else if let after {
                time = max(0.0, after.1 - spacing * Double(after.0 - index))
            }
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
