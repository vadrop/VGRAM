import Foundation
import UIKit
import AVFoundation
import ShazamKit

// MARK: VGRAM — the built-in Shazam (item 228): the playing song's own sound (from its file, not the microphone)
// is matched with Apple's ShazamKit, so a file called "New Recording 4.m4a" or a long id still gets its real title,
// artist and cover, and the lyrics are looked up by those. One answer is kept per song.

struct VGShazamMatch: Codable, Equatable {
    var title: String
    var artist: String
    var artworkURL: String?
    var appleMusicURL: String?
}

private struct VGShazamRecord: Codable {
    var match: VGShazamMatch?
}

enum VGShazamCache {
    static let changed = Notification.Name("VGShazamCacheChanged")

    private static var memory: [Int64: VGShazamMatch?] = [:]
    private static let lock = NSLock()

    private static func url(_ fileId: Int64) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("VGRAM Shazam", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("\(fileId).json")
    }

    /// nil: never tried; .some(nil): tried, the song wasn't found.
    static func load(fileId: Int64) -> VGShazamMatch?? {
        lock.lock()
        if let value = memory[fileId] {
            lock.unlock()
            return .some(value)
        }
        lock.unlock()
        guard let data = try? Data(contentsOf: url(fileId)), let record = try? JSONDecoder().decode(VGShazamRecord.self, from: data) else {
            return nil
        }
        lock.lock()
        memory[fileId] = record.match
        lock.unlock()
        return .some(record.match)
    }

    static func match(fileId: Int64) -> VGShazamMatch? {
        if case let .some(value) = load(fileId: fileId) {
            return value
        }
        return nil
    }

    static func save(_ match: VGShazamMatch?, fileId: Int64) {
        lock.lock()
        memory[fileId] = match
        lock.unlock()
        if let data = try? JSONEncoder().encode(VGShazamRecord(match: match)) {
            try? data.write(to: url(fileId), options: .atomic)
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }
}

/// The reason the last attempt failed, if Apple refused it (for example when this signature has no ShazamKit).
var vgShazamLastError: String? {
    return UserDefaults.standard.string(forKey: "vadogram.shazamLastError")
}

/// A title that is really a file name or a long id: the song's own tags say nothing useful.
func vgLooksLikeFileName(_ title: String) -> Bool {
    let value = title.trimmingCharacters(in: .whitespaces)
    if value.isEmpty {
        return true
    }
    let lower = value.lowercased()
    for ext in [".mp3", ".m4a", ".aac", ".wav", ".ogg", ".opus", ".flac", ".mp4"] where lower.hasSuffix(ext) {
        return true
    }
    for prefix in ["new recording", "новая запись", "audio_", "audio ", "voice", "запись", "track", "трек"] where lower.hasPrefix(prefix) {
        return true
    }
    // A long run of letters and digits with no spaces (a UUID or a hash)
    let letters = value.filter { $0.isLetter || $0.isNumber }
    if !value.contains(" ") && letters.count >= 16 && value.contains(where: { $0.isNumber }) {
        return true
    }
    return false
}

private final class VGShazamRequest: NSObject, SHSessionDelegate {
    private static var active = Set<VGShazamRequest>()
    private static let queue = DispatchQueue(label: "vgram.shazam", qos: .utility)

    private let session = SHSession()
    private var signatures: [SHSignature]
    private let completion: (VGShazamMatch?, Error?) -> Void
    private var finished = false
    private var lastError: Error?

    private init(signatures: [SHSignature], completion: @escaping (VGShazamMatch?, Error?) -> Void) {
        self.signatures = signatures
        self.completion = completion
        super.init()
        self.session.delegate = self
    }

    static func run(path: String, completion: @escaping (VGShazamMatch?, Error?) -> Void) {
        queue.async {
            let signatures = vgShazamSignatures(path: path)
            DispatchQueue.main.async {
                guard !signatures.isEmpty else {
                    completion(nil, nil)
                    return
                }
                let request = VGShazamRequest(signatures: signatures, completion: completion)
                active.insert(request)
                request.next()
            }
        }
    }

    private func next() {
        guard !self.finished else {
            return
        }
        guard !self.signatures.isEmpty else {
            self.finish(nil, self.lastError)
            return
        }
        let signature = self.signatures.removeFirst()
        self.session.match(signature)
    }

    private func finish(_ match: VGShazamMatch?, _ error: Error?) {
        guard !self.finished else {
            return
        }
        self.finished = true
        self.completion(match, error)
        VGShazamRequest.active.remove(self)
    }

    func session(_ session: SHSession, didFind match: SHMatch) {
        let item = match.mediaItems.first
        DispatchQueue.main.async {
            guard let item, let title = item.title, !title.isEmpty else {
                self.next()
                return
            }
            self.finish(VGShazamMatch(title: title, artist: item.artist ?? "", artworkURL: item.artworkURL?.absoluteString, appleMusicURL: item.appleMusicURL?.absoluteString), nil)
        }
    }

    func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
        DispatchQueue.main.async {
            if let error {
                // Apple refused the request itself (no match comes without an error): another piece won't help
                self.lastError = error
                self.finish(nil, error)
                return
            }
            self.next()
        }
    }
}

/// Up to three 12-second pieces of the song (from a third in, the middle, and the start), as 44.1 kHz mono.
private func vgShazamSignatures(path: String) -> [SHSignature] {
    guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)) else {
        return []
    }
    let inputFormat = file.processingFormat
    guard let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100.0, channels: 1, interleaved: false), let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
        return []
    }
    let total = file.length
    let rate = inputFormat.sampleRate
    let piece = AVAudioFramePosition(12.0 * rate)
    var starts: [AVAudioFramePosition] = []
    if total > piece * 2 {
        starts = [total / 3, total / 2, min(AVAudioFramePosition(5.0 * rate), total - piece)]
    } else {
        starts = [0]
    }
    var result: [SHSignature] = []
    for start in starts {
        let length = AVAudioFrameCount(min(piece, total - start))
        guard length > AVAudioFrameCount(rate * 3.0), let input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: length) else {
            continue
        }
        file.framePosition = start
        guard (try? file.read(into: input, frameCount: length)) != nil else {
            continue
        }
        let capacity = AVAudioFrameCount(Double(input.frameLength) * 44100.0 / rate) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else {
            continue
        }
        converter.reset()
        var given = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError, withInputFrom: { _, status in
            if given {
                status.pointee = .endOfStream
                return nil
            }
            given = true
            status.pointee = .haveData
            return input
        })
        if conversionError != nil || output.frameLength == 0 {
            continue
        }
        let generator = SHSignatureGenerator()
        if (try? generator.append(output, at: nil)) != nil {
            result.append(generator.signature())
        }
    }
    return result
}

/// Recognises the song in the file once and keeps the answer. `completion` runs on the main queue.
func vgShazamIdentify(path: String, fileId: Int64, completion: @escaping (VGShazamMatch?) -> Void) {
    if case let .some(value) = VGShazamCache.load(fileId: fileId) {
        completion(value)
        return
    }
    VGShazamRequest.run(path: path, completion: { match, error in
        if let error {
            // Not kept: it may work after the next install or with the network back
            UserDefaults.standard.set((error as NSError).localizedDescription + " (" + (error as NSError).domain + " \((error as NSError).code))", forKey: "vadogram.shazamLastError")
            completion(nil)
            return
        }
        UserDefaults.standard.removeObject(forKey: "vadogram.shazamLastError")
        VGShazamCache.save(match, fileId: fileId)
        completion(match)
    })
}

/// The cover Apple has for the song, for songs that have none of their own.
func vgShazamArtwork(_ match: VGShazamMatch, completion: @escaping (UIImage?) -> Void) {
    guard let string = match.artworkURL, let url = URL(string: string), url.scheme == "https" else {
        completion(nil)
        return
    }
    URLSession.shared.dataTask(with: url, completionHandler: { data, _, _ in
        let image = data.flatMap { UIImage(data: $0) }
        DispatchQueue.main.async {
            completion(image)
        }
    }).resume()
}
