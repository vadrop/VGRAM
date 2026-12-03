// MARK: VGRAM — the words of a song recognised by Whisper on the phone (item 193). Apple's speech recognition is
// built for talking and loses most sung words, so songs without lyrics anywhere are read by OpenAI's Whisper
// model (whisper.cpp), which was trained on all kinds of audio, music included. The model file is downloaded once
// (Hugging Face, the whisper.cpp model page) and kept on the phone; the song itself never leaves the phone.
import Foundation
import AVFoundation
import SwiftSignalKit
import VGWhisper
import SGSimpleSettings

enum VGWhisperModel {
    static let changed = Notification.Name("vadogram.whisperModelChanged")

    /// MARK: VGRAM — which model hears the words (item 210): Whisper Tiny, Base, Small (default), Large v3 Turbo, or
    /// the iPhone's own recognition. Before the choice existed, a switch picked Small or Base.
    static var choice: String {
        return VadoGramSettings.lyricsModel
    }

    /// The iPhone's own recognition instead of Whisper.
    static var usesApple: Bool {
        return choice == "apple"
    }

    static var fileName: String {
        return fileName(for: choice)
    }

    static func fileName(for choice: String) -> String {
        switch choice {
        case "tiny":
            return "ggml-tiny-q5_1.bin"
        case "base":
            return "ggml-base-q5_1.bin"
        case "turbo":
            return "ggml-large-v3-turbo-q5_0.bin"
        case "large":
            return "ggml-large-v3-q5_0.bin"
        default:
            return "ggml-small-q5_1.bin"
        }
    }

    static var sizeText: String {
        switch choice {
        case "tiny":
            return "31"
        case "base":
            return "60"
        case "turbo":
            return "570"
        case "large":
            return "1100"
        default:
            return "190"
        }
    }

    static func remoteURL(for choice: String) -> URL {
        return URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/" + fileName(for: choice))!
    }

    /// MARK: VGRAM — matching found lyrics to the voice needs far less than recognising unknown words (item 218): it
    /// runs on the light Base model (Tiny when that is chosen), so the phone doesn't heat up for it
    static var alignmentChoice: String {
        return choice == "tiny" ? "tiny" : "base"
    }

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        var url = base.appendingPathComponent("VGRAM Whisper", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }

    static var path: URL {
        return path(for: choice)
    }

    static func path(for choice: String) -> URL {
        return folder.appendingPathComponent(fileName(for: choice))
    }

    static var isReady: Bool {
        return isReady(for: choice)
    }

    static func isReady(for choice: String) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path(for: choice).path), let size = attributes[.size] as? Int64 else {
            return false
        }
        return size > 20 * 1024 * 1024
    }

    static func removeAll() {
        try? FileManager.default.removeItem(at: folder)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private static var downloadTasks: [String: URLSessionDownloadTask] = [:]
    private static var downloadObservations: [String: NSKeyValueObservation] = [:]
    private static var waiters: [String: [(progress: (Double) -> Void, completion: (Bool) -> Void)]] = [:]

    static func download(progress: @escaping (Double) -> Void, completion: @escaping (Bool) -> Void) {
        download(choice: choice, progress: progress, completion: completion)
    }

    /// Downloads a model once; several callers share one download.
    static func download(choice: String, progress: @escaping (Double) -> Void, completion: @escaping (Bool) -> Void) {
        assert(Thread.isMainThread)
        if isReady(for: choice) {
            completion(true)
            return
        }
        waiters[choice, default: []].append((progress, completion))
        if downloadTasks[choice] != nil {
            return
        }
        let target = path(for: choice)
        let task = URLSession.shared.downloadTask(with: remoteURL(for: choice), completionHandler: { location, response, _ in
            var ok = false
            if let location, let http = response as? HTTPURLResponse, http.statusCode == 200 {
                // A whisper.cpp model starts with the bytes "lmgg"
                if let handle = try? FileHandle(forReadingFrom: location) {
                    let magic = handle.readData(ofLength: 4)
                    try? handle.close()
                    if magic == Data([0x6c, 0x6d, 0x67, 0x67]) {
                        try? FileManager.default.removeItem(at: target)
                        ok = (try? FileManager.default.moveItem(at: location, to: target)) != nil
                    }
                }
            }
            DispatchQueue.main.async {
                downloadTasks[choice] = nil
                downloadObservations[choice] = nil
                let list = waiters[choice] ?? []
                waiters[choice] = nil
                for waiter in list {
                    waiter.completion(ok && isReady(for: choice))
                }
                NotificationCenter.default.post(name: changed, object: nil)
            }
        })
        downloadObservations[choice] = task.progress.observe(\.fractionCompleted, changeHandler: { value, _ in
            let fraction = value.fractionCompleted
            DispatchQueue.main.async {
                for waiter in waiters[choice] ?? [] {
                    waiter.progress(fraction)
                }
            }
        })
        downloadTasks[choice] = task
        task.resume()
    }
}

/// The song decoded to 16 kHz mono, as Whisper wants it.
func vgDecodeSongForWhisper(path: String) -> [Float]? {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else {
        return nil
    }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: 16000,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false
    ])
    guard reader.canAdd(output) else {
        return nil
    }
    reader.add(output)
    guard reader.startReading() else {
        return nil
    }
    var samples: [Float] = []
    samples.reserveCapacity(16000 * 240)
    while let buffer = output.copyNextSampleBuffer() {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else {
            continue
        }
        let length = CMBlockBufferGetDataLength(block)
        let count = length / MemoryLayout<Float>.size
        if count == 0 {
            continue
        }
        let start = samples.count
        samples.append(contentsOf: repeatElement(0.0, count: count))
        samples.withUnsafeMutableBytes { pointer in
            let _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: pointer.baseAddress!.advanced(by: start * MemoryLayout<Float>.size))
        }
    }
    if reader.status == .failed || samples.isEmpty {
        return nil
    }
    // MARK: VGRAM — the voice stands out more for the model (item 215): bass and kick drum below ~120 Hz are taken
    // away (a 2nd-order Butterworth high-pass), the sung words lie above them
    do {
        let rate: Double = 16000.0
        let cutoff: Double = 120.0
        let w0 = 2.0 * Double.pi * cutoff / rate
        let alpha = sin(w0) / (2.0 * 0.7071)
        let cosW0 = cos(w0)
        let a0 = 1.0 + alpha
        let b0 = Float(((1.0 + cosW0) / 2.0) / a0)
        let b1 = Float(-(1.0 + cosW0) / a0)
        let b2 = b0
        let a1 = Float((-2.0 * cosW0) / a0)
        let a2 = Float((1.0 - alpha) / a0)
        var x1: Float = 0.0, x2: Float = 0.0, y1: Float = 0.0, y2: Float = 0.0
        for i in 0 ..< samples.count {
            let x0 = samples[i]
            let y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x0
            y2 = y1
            y1 = y0
            samples[i] = y0
        }
    }
    // Louder quiet recordings help the model; the loudest point goes to 0.9
    var peak: Float = 0.0
    for sample in samples {
        peak = max(peak, abs(sample))
    }
    if peak > 0.0001 && peak < 0.9 {
        let gain = 0.9 / peak
        for i in 0 ..< samples.count {
            samples[i] *= gain
        }
    }
    return samples
}

private let vgWhisperQueue = DispatchQueue(label: "vgram.whisper", qos: .userInitiated)

/// Phrases Whisper is known to invent over music or silence (subtitle credits and the like).
private func vgWhisperIsHallucination(_ text: String) -> Bool {
    let lower = text.lowercased()
    let known = ["субтитр", "dimatorzok", "продолжение следует", "спасибо за просмотр", "подписывайтесь", "редактор субтитров", "корректор", "thank you for watching", "thanks for watching", "subtitles by", "amara.org", "♪♪♪"]
    if known.contains(where: { lower.contains($0) }) {
        return true
    }
    return !text.contains(where: { $0.isLetter })
}

/// Recognises the song with Whisper. `partial` gets the lines found so far, `progress` 0...1; `completion` gets
/// all lines, or nil when Whisper could not run (no model, out of memory), so the caller can fall back.
func vgWhisperRecognizeLyrics(path: String, title: String, artist: String, lyricsPrompt: String? = nil, modelChoice: String? = nil, light: Bool = false, language forcedLanguage: String? = nil, partial: @escaping ([VGLyricsLine]) -> Void, progress: @escaping (Double) -> Void, completion: @escaping ([VGLyricsLine]?) -> Void) -> Disposable {
    let cancelled = Atomic<Bool>(value: false)
    let engineBox = Atomic<VGWhisper?>(value: nil)
    let modelPath = VGWhisperModel.path(for: modelChoice ?? VGWhisperModel.choice).path
    vgWhisperQueue.async {
        if cancelled.with({ $0 }) {
            return
        }
        guard let samples = vgDecodeSongForWhisper(path: path), let engine = VGWhisper(modelPath: modelPath) else {
            DispatchQueue.main.async {
                completion(nil)
            }
            return
        }
        let _ = engineBox.swap(engine)
        if cancelled.with({ $0 }) {
            return
        }
        let sample = title + " " + artist
        let cyrillic = sample.unicodeScalars.contains(where: { (0x0400 ... 0x04FF).contains($0.value) })
        // MARK: VGRAM — songs are heard only as Russian or English (item 219): a Cyrillic name means Russian,
        // otherwise the model picks the closer of the two by listening
        let language = forcedLanguage ?? (cyrillic ? "ru" : "ruen")
        var prompt: String?
        if !title.isEmpty {
            prompt = artist.isEmpty ? title + "." : artist + " — " + title + "."
        }
        // MARK: VGRAM — when the lyrics are known, they lead Whisper to the right words (item 206)
        if let lyricsPrompt, !lyricsPrompt.isEmpty {
            prompt = String(lyricsPrompt.prefix(400))
        }
        var lines: [VGLyricsLine] = []
        var lastText = ""
        var repeats = 0
        // Fewer cores for background work, so the phone stays cool (item 218)
        let threads = light ? 2 : max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
        let result = samples.withUnsafeBufferPointer { buffer -> String? in
            return engine.transcribeSamples(buffer.baseAddress!, count: buffer.count, language: language, prompt: prompt, threads: threads, segment: { segment in
                let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty || vgWhisperIsHallucination(text) {
                    return
                }
                // The same phrase again and again is a decoding loop, not the chorus
                if text == lastText {
                    repeats += 1
                    if repeats >= 2 {
                        return
                    }
                } else {
                    repeats = 0
                    lastText = text
                }
                var words = segment.words.map { VGLyricsWord(text: $0.text, time: $0.time) }
                if words.isEmpty {
                    words = text.split(separator: " ").map { VGLyricsWord(text: String($0), time: nil) }
                    if !words.isEmpty {
                        words[0] = VGLyricsWord(text: words[0].text, time: segment.start)
                    }
                }
                // Long phrases are split into lines of up to eight words
                var chunk: [VGLyricsWord] = []
                for word in words {
                    chunk.append(word)
                    if chunk.count >= 8 {
                        lines.append(VGLyricsLine(time: chunk.first?.time ?? segment.start, text: chunk.map { $0.text }.joined(separator: " "), words: chunk))
                        chunk = []
                    }
                }
                if !chunk.isEmpty {
                    lines.append(VGLyricsLine(time: chunk.first?.time ?? segment.start, text: chunk.map { $0.text }.joined(separator: " "), words: chunk))
                }
                let snapshot = lines
                DispatchQueue.main.async {
                    if !cancelled.with({ $0 }) {
                        partial(snapshot)
                    }
                }
            }, progress: { value in
                DispatchQueue.main.async {
                    progress(Double(value) / 100.0)
                }
            })
        }
        let _ = engineBox.swap(nil)
        let finalLines = lines
        DispatchQueue.main.async {
            if cancelled.with({ $0 }) {
                return
            }
            completion(result == nil ? nil : finalLines)
        }
    }
    return ActionDisposable {
        let _ = cancelled.swap(true)
        engineBox.with { $0?.cancel() }
    }
}

/// Recognised words are kept per song file, so a song is recognised only once (also songs that aren't downloaded).
enum VGRecognizedLyricsCache {
    private static var folder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = base.appendingPathComponent("VGRAM Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load(fileId: Int64) -> [VGLyricsLine]? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("\(fileId).whisper.json")) else {
            return nil
        }
        return try? JSONDecoder().decode([VGLyricsLine].self, from: data)
    }

    static func save(_ lines: [VGLyricsLine], fileId: Int64) {
        guard !lines.isEmpty, let data = try? JSONEncoder().encode(lines) else {
            return
        }
        try? data.write(to: folder.appendingPathComponent("\(fileId).whisper.json"), options: .atomic)
    }

    static func remove(fileId: Int64) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(fileId).whisper.json"))
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(fileId).aligned.json"))
    }

    // MARK: VGRAM — the found lyrics with the times they are sung at (item 206), kept per song file
    static func loadAligned(fileId: Int64, textKey: Int) -> [VGLyricsLine]? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("\(fileId).aligned.json")), let lines = try? JSONDecoder().decode([VGLyricsLine].self, from: data) else {
            return nil
        }
        return vgLyricsTextKey(lines) == textKey ? lines : nil
    }

    static func saveAligned(_ lines: [VGLyricsLine], fileId: Int64) {
        guard !lines.isEmpty, let data = try? JSONEncoder().encode(lines) else {
            return
        }
        try? data.write(to: folder.appendingPathComponent("\(fileId).aligned.json"), options: .atomic)
    }
}

// MARK: VGRAM — the found lyrics follow the voice (item 206): the song is heard by Whisper, its words are matched to
// the lyrics' words, and every line and word takes the time it is actually sung at. Lines of a library often start a
// little early or late, or come from another version of the song; only the words' own times fix that.
private func vgAlignNormalize(_ text: String) -> String {
    let lowered = text.lowercased().replacingOccurrences(of: "ё", with: "е")
    return String(String.UnicodeScalarView(lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
}

private func vgAlignSimilarity(_ a: String, _ b: String) -> Double {
    if a == b {
        return 1.0
    }
    if a.isEmpty || b.isEmpty {
        return 0.0
    }
    let x = Array(a), y = Array(b)
    if abs(x.count - y.count) > max(x.count, y.count) / 2 + 1 {
        return 0.0
    }
    var previous = Array(0 ... y.count)
    var current = [Int](repeating: 0, count: y.count + 1)
    for i in 1 ... x.count {
        current[0] = i
        for j in 1 ... y.count {
            current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
        }
        swap(&previous, &current)
    }
    return 1.0 - Double(previous[y.count]) / Double(max(x.count, y.count))
}

/// The lyrics with the times of the recognised words (nil when too few words matched), and the share of the lyrics'
/// words that were heard.
func vgAlignLyrics(_ lines: [VGLyricsLine], recognized: [VGLyricsLine]) -> (lines: [VGLyricsLine]?, matched: Double) {
    // The lyrics' words, each knowing its line
    var lyricWords: [(line: Int, text: String, key: String)] = []
    var lineWords: [[String]] = []
    for (index, line) in lines.enumerated() {
        let words = line.text.split(separator: " ").map(String.init)
        lineWords.append(words)
        for word in words {
            let key = vgAlignNormalize(word)
            if !key.isEmpty {
                lyricWords.append((index, word, key))
            }
        }
    }
    var heard: [(key: String, time: Double)] = []
    for line in recognized {
        for word in line.words {
            let key = vgAlignNormalize(word.text)
            if !key.isEmpty, let time = word.time {
                heard.append((key, time))
            }
        }
    }
    let n = lyricWords.count, m = heard.count
    if n < 4 || m < 4 || n * m > 2_500_000 {
        return (nil, 0.0)
    }
    // Needleman–Wunsch: a matched pair scores by how alike the words are, a skipped word costs a little
    let gap = -0.35
    var score = [[Double]](repeating: [Double](repeating: 0.0, count: m + 1), count: n + 1)
    var move = [[UInt8]](repeating: [UInt8](repeating: 0, count: m + 1), count: n + 1)
    for i in 1 ... n {
        score[i][0] = Double(i) * gap
        move[i][0] = 1
    }
    for j in 1 ... m {
        score[0][j] = Double(j) * gap
        move[0][j] = 2
    }
    for i in 1 ... n {
        for j in 1 ... m {
            let similarity = vgAlignSimilarity(lyricWords[i - 1].key, heard[j - 1].key)
            let diagonal = score[i - 1][j - 1] + (similarity >= 0.6 ? 1.0 + similarity : -0.6)
            let up = score[i - 1][j] + gap
            let left = score[i][j - 1] + gap
            if diagonal >= up && diagonal >= left {
                score[i][j] = diagonal
                move[i][j] = 0
            } else if up >= left {
                score[i][j] = up
                move[i][j] = 1
            } else {
                score[i][j] = left
                move[i][j] = 2
            }
        }
    }
    var times = [Double?](repeating: nil, count: n)
    var i = n, j = m
    var matched = 0
    while i > 0 || j > 0 {
        if i > 0 && j > 0 && move[i][j] == 0 {
            if vgAlignSimilarity(lyricWords[i - 1].key, heard[j - 1].key) >= 0.6 {
                times[i - 1] = heard[j - 1].time
                matched += 1
            }
            i -= 1
            j -= 1
        } else if i > 0 && (j == 0 || move[i][j] == 1) {
            i -= 1
        } else {
            j -= 1
        }
    }
    let fraction = Double(matched) / Double(n)
    if fraction < 0.3 {
        return (nil, fraction)
    }
    // Times only go forward: a match that jumps back is dropped
    var last = -1.0
    for k in 0 ..< n {
        if let time = times[k] {
            if time < last {
                times[k] = nil
            } else {
                last = time
            }
        }
    }
    // The words in between take times spread evenly between the matched ones around them; before the first and after
    // the last, the library's own line times moved by the nearest known shift
    let known = (0 ..< n).filter { times[$0] != nil }
    guard let firstKnown = known.first, let lastKnown = known.last else {
        return (nil, fraction)
    }
    func libraryTime(_ k: Int) -> Double? {
        return lines[lyricWords[k].line].time
    }
    let headShift = libraryTime(firstKnown).map { times[firstKnown]! - $0 } ?? 0.0
    let tailShift = libraryTime(lastKnown).map { times[lastKnown]! - $0 } ?? 0.0
    for k in 0 ..< n where times[k] == nil {
        if k < firstKnown {
            times[k] = libraryTime(k).map { $0 + headShift } ?? max(0.0, times[firstKnown]! - Double(firstKnown - k) * 0.35)
        } else if k > lastKnown {
            times[k] = libraryTime(k).map { $0 + tailShift } ?? times[lastKnown]! + Double(k - lastKnown) * 0.35
        } else {
            let before = known.last(where: { $0 < k }) ?? firstKnown
            let after = known.first(where: { $0 > k }) ?? lastKnown
            let t0 = times[before]!, t1 = times[after]!
            times[k] = t0 + (t1 - t0) * Double(k - before) / Double(max(1, after - before))
        }
    }
    // Back into lines: a line starts with its first word, a line without words between its neighbours
    var result: [VGLyricsLine] = []
    var cursor = 0
    var lineTimes = [Double?](repeating: nil, count: lines.count)
    var lineWordTimes: [[Double?]] = lineWords.map { [Double?](repeating: nil, count: $0.count) }
    for (index, words) in lineWords.enumerated() {
        for (w, word) in words.enumerated() {
            if !vgAlignNormalize(word).isEmpty, cursor < n {
                lineWordTimes[index][w] = times[cursor]
                if lineTimes[index] == nil {
                    lineTimes[index] = times[cursor]
                }
                cursor += 1
            }
        }
    }
    for index in 0 ..< lines.count where lineTimes[index] == nil {
        let before = (0 ..< index).last(where: { lineTimes[$0] != nil }).flatMap { lineTimes[$0] }
        let after = ((index + 1) ..< lines.count).first(where: { lineTimes[$0] != nil }).flatMap { lineTimes[$0] }
        if let before, let after {
            lineTimes[index] = (before + after) / 2.0
        } else if let before {
            lineTimes[index] = before + 1.0
        } else if let after {
            lineTimes[index] = max(0.0, after - 1.0)
        } else {
            lineTimes[index] = 0.0
        }
    }
    var lastLineTime = 0.0
    for (index, line) in lines.enumerated() {
        let time = max(lastLineTime, lineTimes[index] ?? lastLineTime)
        lastLineTime = time
        var words: [VGLyricsWord] = []
        var lastWord = time
        for (w, word) in lineWords[index].enumerated() {
            let wordTime = max(lastWord, lineWordTimes[index][w] ?? lastWord)
            lastWord = wordTime
            words.append(VGLyricsWord(text: word, time: wordTime))
        }
        if words.isEmpty {
            words = [VGLyricsWord(text: line.text, time: time)]
        }
        result.append(VGLyricsLine(time: time, text: line.text, words: words))
    }
    return (result, fraction)
}

/// The words of the lyrics, to tell whether kept times belong to the same text.
func vgLyricsTextKey(_ lines: [VGLyricsLine]) -> Int {
    var hash = 5381
    for line in lines {
        for scalar in line.text.unicodeScalars {
            hash = (hash &* 33) &+ Int(scalar.value)
        }
        hash = (hash &* 33) &+ 10
    }
    return hash
}
