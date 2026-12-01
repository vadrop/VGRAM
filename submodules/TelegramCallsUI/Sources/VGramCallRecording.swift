// MARK: VGram — recording of 1:1 voice calls, on this device only. The audio tap (GGCallAudio) is from
// Ghostgram (GPL-2.0); this writer is VGram's own. Both sides are mixed into one mono AAC file
// (the other side as played, your microphone as sent). Nothing is uploaded anywhere.
import Foundation
import AVFoundation
import SwiftSignalKit
import TelegramCore
import TelegramVoip
import GGCallAudio

public let vgCallRecordingChangedNotification = Notification.Name("vadogram.callRecordingChanged")

public enum VGCallRecordings {
    /// Folder with the recordings: Documents/VGram/CallRecordings (survives app updates, not uploaded).
    public static var directory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("VGram", isDirectory: true).appendingPathComponent("CallRecordings", isDirectory: true)
    }

    public static var isEnabled: Bool {
        return UserDefaults.standard.bool(forKey: "vadogram.recordCalls")
    }

    static var includesOwnVoice: Bool {
        return (UserDefaults.standard.object(forKey: "vadogram.recordCallsOwnVoice") as? Bool) ?? true
    }

    /// Call ids being recorded right now (main thread).
    public private(set) static var activeCallIds = Set<CallSessionInternalId>()

    static func setActive(_ id: CallSessionInternalId, _ active: Bool) {
        if active {
            self.activeCallIds.insert(id)
        } else {
            self.activeCallIds.remove(id)
        }
        NotificationCenter.default.post(name: vgCallRecordingChangedNotification, object: nil)
    }

    static func fileName(peerTitle: String, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        var safeTitle = peerTitle.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")).joined(separator: " ")
        safeTitle = safeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if safeTitle.count > 40 {
            safeTitle = String(safeTitle.prefix(40))
        }
        if safeTitle.isEmpty {
            safeTitle = "call"
        }
        return "\(formatter.string(from: date)) \(safeTitle).m4a"
    }
}

/// One recorded call. Main thread for start/finish; the file is written on `queue`.
final class VGCallRecordingSession {
    let callId: CallSessionInternalId
    private let effects: GGCallAudioEffects
    private let peerTitle: String
    private let queue = Queue(name: "app.vadrop.vgram.callRecording")

    // Session queue only.
    private var file: AVAudioFile?
    private var fileURL: URL?
    private var fileSampleRate: Int32 = 0
    private var framesWritten: Int64 = 0
    private var drainTimer: SwiftSignalKit.Timer?

    init(callId: CallSessionInternalId, effects: GGCallAudioEffects, peerTitle: String) {
        self.callId = callId
        self.effects = effects
        self.peerTitle = peerTitle
    }

    func start() {
        self.effects.startRecording(includingMicrophone: VGCallRecordings.includesOwnVoice)
        VGCallRecordings.setActive(self.callId, true)
        let queue = self.queue
        queue.async { [weak self] in
            guard let self else {
                return
            }
            let timer = SwiftSignalKit.Timer(timeout: 0.5, repeat: true, completion: { [weak self] in
                self?.drain()
            }, queue: queue)
            self.drainTimer = timer
            timer.start()
        }
    }

    func finish() {
        VGCallRecordings.setActive(self.callId, false)
        self.queue.async { [self] in
            self.drainTimer?.invalidate()
            self.drainTimer = nil
            self.drain()
            self.closeFile()
            self.effects.stopRecording()
        }
    }

    private func drain() {
        guard let chunk = self.effects.drainRecording() else {
            return
        }
        let sampleRate = chunk.sampleRate
        let data = chunk.samples
        let frameCount = data.count / MemoryLayout<Int16>.size
        guard sampleRate > 0, frameCount > 0 else {
            return
        }
        if self.file == nil || self.fileSampleRate != sampleRate {
            self.closeFile()
            self.openFile(sampleRate: sampleRate)
        }
        guard let file = self.file, let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)) else {
            return
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        data.withUnsafeBytes { raw in
            if let source = raw.baseAddress, let destination = buffer.int16ChannelData?[0] {
                memcpy(destination, source, frameCount * MemoryLayout<Int16>.size)
            }
        }
        do {
            try file.write(from: buffer)
            self.framesWritten += Int64(frameCount)
        } catch {
        }
    }

    private func openFile(sampleRate: Int32) {
        let directory = VGCallRecordings.directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(VGCallRecordings.fileName(peerTitle: self.peerTitle, date: Date()))
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Double(sampleRate),
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64000
        ]
        self.file = try? AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        self.fileURL = self.file != nil ? url : nil
        self.fileSampleRate = sampleRate
        self.framesWritten = 0
    }

    private func closeFile() {
        guard let url = self.fileURL else {
            self.file = nil
            return
        }
        let seconds = self.fileSampleRate > 0 ? Double(self.framesWritten) / Double(self.fileSampleRate) : 0.0
        self.file = nil
        self.fileURL = nil
        // Shorter than a second: nothing worth keeping.
        if seconds < 1.0 {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
