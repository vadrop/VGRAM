// MARK: VGRAM — the words of a song recognised by Whisper on the phone (item 193). Apple's speech recognition is
// built for talking and loses most sung words, so songs without lyrics anywhere are read by OpenAI's Whisper
// model (whisper.cpp), which was trained on all kinds of audio, music included. The model file is downloaded once
// (Hugging Face, the whisper.cpp model page) and kept on the phone; the song itself never leaves the phone.
import Foundation
import AVFoundation
import SwiftSignalKit
import VGWhisper

enum VGWhisperModel {
    static let changed = Notification.Name("vadogram.whisperModelChanged")

    /// The accurate model (small) by default; the fast one (base) when the setting is off.
    static var useSmall: Bool {
        return (UserDefaults.standard.object(forKey: "vadogram.whisperSmall") as? Bool) ?? true
    }

    static var fileName: String {
        return useSmall ? "ggml-small-q5_1.bin" : "ggml-base-q5_1.bin"
    }

    static var sizeText: String {
        return useSmall ? "190" : "60"
    }

    static var remoteURL: URL {
        return URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/" + fileName)!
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
        return folder.appendingPathComponent(fileName)
    }

    static var isReady: Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path.path), let size = attributes[.size] as? Int64 else {
            return false
        }
        return size > 20 * 1024 * 1024
    }

    static func removeAll() {
        try? FileManager.default.removeItem(at: folder)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private static var downloadTask: URLSessionDownloadTask?
    private static var downloadObservation: NSKeyValueObservation?
    private static var waiters: [(progress: (Double) -> Void, completion: (Bool) -> Void)] = []

    /// Downloads the model once; several callers share one download.
    static func download(progress: @escaping (Double) -> Void, completion: @escaping (Bool) -> Void) {
        assert(Thread.isMainThread)
        if isReady {
            completion(true)
            return
        }
        waiters.append((progress, completion))
        if downloadTask != nil {
            return
        }
        let target = path
        let task = URLSession.shared.downloadTask(with: remoteURL, completionHandler: { location, response, _ in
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
                downloadTask = nil
                downloadObservation = nil
                let list = waiters
                waiters = []
                for waiter in list {
                    waiter.completion(ok && isReady)
                }
                NotificationCenter.default.post(name: changed, object: nil)
            }
        })
        downloadObservation = task.progress.observe(\.fractionCompleted, changeHandler: { value, _ in
            let fraction = value.fractionCompleted
            DispatchQueue.main.async {
                for waiter in waiters {
                    waiter.progress(fraction)
                }
            }
        })
        downloadTask = task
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
func vgWhisperRecognizeLyrics(path: String, title: String, artist: String, partial: @escaping ([VGLyricsLine]) -> Void, progress: @escaping (Double) -> Void, completion: @escaping ([VGLyricsLine]?) -> Void) -> Disposable {
    let cancelled = Atomic<Bool>(value: false)
    let engineBox = Atomic<VGWhisper?>(value: nil)
    let modelPath = VGWhisperModel.path.path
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
        let language = cyrillic ? "ru" : "auto"
        var prompt: String?
        if !title.isEmpty {
            prompt = artist.isEmpty ? title + "." : artist + " — " + title + "."
        }
        var lines: [VGLyricsLine] = []
        var lastText = ""
        var repeats = 0
        let threads = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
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
    }
}
