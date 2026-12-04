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

private struct VGHeardWord {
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
    private let completion: ([VGLyricsLine]) -> Void
    private let ru: Bool
    private var transcription: ChatInputDictationMessageTranscription?
    private var isCancelled = false
    private var heard: [VGHeardWord] = []
    private var windows: [(start: Double, samples: [Float])] = []
    private var holdsModels = false

    private static let windowLength: Double = 120.0
    private static let maxDuration: Double = 600.0

    static var isSupported: Bool {
        return DictationDeviceCapability.supportsTinyASR
    }

    /// Starts recognising; returns the cancel.
    static func start(context: AccountContext, path: String, ru: Bool, status: @escaping (String) -> Void, completion: @escaping ([VGLyricsLine]) -> Void) -> () -> Void {
        self.current?.cancel()
        let job = VGSongRecognition(context: context, path: path, ru: ru, status: status, completion: completion)
        self.current = job
        job.run()
        return { [weak job] in
            job?.cancel()
        }
    }

    private init(context: AccountContext, path: String, ru: Bool, status: @escaping (String) -> Void, completion: @escaping ([VGLyricsLine]) -> Void) {
        self.context = context
        self.path = path
        self.ru = ru
        self.status = status
        self.completion = completion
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
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let samples = vgReadSongSamples(path: path, maxDuration: VGSongRecognition.maxDuration) ?? []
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
        let lines = vgLinesFromWords(self.heard)
        self.completion(lines.count >= 2 ? lines : [])
    }
}
