// MARK: VGram — recording of 1:1 voice calls, on this device only. The audio tap (GGCallAudio) is from
// Ghostgram (GPL-2.0); this writer is VGram's own. Both sides are mixed into one mono AAC file
// (the other side as played, your microphone as sent). In a video call there is also an .mp4 with picture and
// sound: the other side fills the frame, your camera sits in a corner. Nothing is uploaded anywhere.
import Foundation
import AVFoundation
import CoreImage
import ImageIO
import CoreMedia
import QuartzCore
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

    /// Item 260: the recordings stay on this phone only: out of iCloud and computer backups, readable once the phone
    /// has been unlocked after starting (a call can be recorded on the lock screen).
    static func protectDirectory() {
        var url = VGCallRecordings.directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
    }

    public static var isEnabled: Bool {
        return UserDefaults.standard.bool(forKey: "vadogram.recordCalls")
    }

    static var recordsVideo: Bool {
        return (UserDefaults.standard.object(forKey: "vadogram.recordVideoCalls") as? Bool) ?? true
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

    static func fileName(peerTitle: String, date: Date, fileExtension: String = "m4a") -> String {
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
        return "\(formatter.string(from: date)) \(safeTitle).\(fileExtension)"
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
    private var audioURLs: [URL] = []
    private let startTime = CACurrentMediaTime()
    private var video: VGVideoCallRecorder?
    private var videoDisposables: [String: Disposable] = [:]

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

    /// Feeds one side's camera into the video file (`key` is "remote" or "local"); a new signal for a key replaces the old one.
    func attachVideo(key: String, isLocal: Bool, signal: Signal<OngoingGroupCallContext.VideoFrameData, NoError>) {
        guard VGCallRecordings.recordsVideo else {
            return
        }
        let queue = self.queue
        let disposable = (signal |> deliverOn(queue)).start(next: { [weak self] frame in
            guard let self else {
                return
            }
            if self.video == nil {
                let url = VGCallRecordings.directory.appendingPathComponent(VGCallRecordings.fileName(peerTitle: self.peerTitle, date: Date(), fileExtension: "mp4"))
                self.video = VGVideoCallRecorder(url: url, queue: queue, startOffset: CACurrentMediaTime() - self.startTime)
            }
            self.video?.appendFrame(frame, isLocal: isLocal)
        })
        queue.async { [weak self] in
            guard let self else {
                disposable.dispose()
                return
            }
            self.videoDisposables[key]?.dispose()
            self.videoDisposables[key] = disposable
        }
    }

    func finish() {
        VGCallRecordings.setActive(self.callId, false)
        self.queue.async { [self] in
            self.drainTimer?.invalidate()
            self.drainTimer = nil
            for (_, disposable) in self.videoDisposables {
                disposable.dispose()
            }
            self.videoDisposables.removeAll()
            self.drain()
            self.closeFile()
            self.effects.stopRecording()
            if let video = self.video {
                self.video = nil
                let audioURLs = self.audioURLs
                video.finish(completion: { kept, startOffset in
                    // The video started with the call, so it already holds the whole sound: one file is enough.
                    if kept && startOffset < 5.0 {
                        for url in audioURLs {
                            try? FileManager.default.removeItem(at: url)
                        }
                    }
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: vgCallRecordingChangedNotification, object: nil)
                    }
                })
            }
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
        self.video?.appendAudio(data, sampleRate: sampleRate)
    }

    private func openFile(sampleRate: Int32) {
        let directory = VGCallRecordings.directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        VGCallRecordings.protectDirectory()
        let url = directory.appendingPathComponent(VGCallRecordings.fileName(peerTitle: self.peerTitle, date: Date()))
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Double(sampleRate),
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64000
        ]
        self.file = try? AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        self.fileURL = self.file != nil ? url : nil
        if self.file != nil {
            self.audioURLs.append(url)
        }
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

/// The .mp4 of a video call: 720×1280, the other side's camera fitted to the frame and your own camera in the top
/// right corner (full frame while the other side shows none), with the same mixed sound as the .m4a.
/// Everything runs on the session queue. While the app is in the background iOS delivers no video frames, so those
/// stretches are black with the sound going on.
final class VGVideoCallRecorder {
    private static let canvas = CGSize(width: 720.0, height: 1280.0)
    private static let framesPerSecond = 25.0

    private let url: URL
    private let queue: Queue
    let startOffset: Double
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var audioFormat: CMAudioFormatDescription?
    private var audioSampleRate: Int32 = 0
    private var audioFramesWritten: Int64 = 0
    private var startHostTime: Double = 0.0
    private var lastVideoTime: Double = -1.0
    private var frameTimer: SwiftSignalKit.Timer?
    private var failed = false

    private var remoteImage: CIImage?
    private var remoteTime: Double = 0.0
    private var localImage: CIImage?
    private var localTime: Double = 0.0

    init(url: URL, queue: Queue, startOffset: Double) {
        self.url = url
        self.queue = queue
        self.startOffset = startOffset
    }

    func appendFrame(_ frame: OngoingGroupCallContext.VideoFrameData, isLocal: Bool) {
        guard !self.failed, let image = VGVideoCallRecorder.image(frame) else {
            return
        }
        let now = CACurrentMediaTime()
        if isLocal {
            self.localImage = image
            self.localTime = now
        } else {
            self.remoteImage = image
            self.remoteTime = now
        }
        if self.writer == nil {
            self.startWriter()
        }
    }

    func appendAudio(_ samples: Data, sampleRate: Int32) {
        guard !self.failed, let writer = self.writer, writer.status == .writing, let audioInput = self.audioInput else {
            return
        }
        if self.audioFormat == nil {
            var description = AudioStreamBasicDescription(mSampleRate: Float64(sampleRate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked, mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
            var format: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
            self.audioFormat = format
            self.audioSampleRate = sampleRate
        }
        // The writer was set up for one sample rate; a change mid-call keeps the picture and drops that sound.
        guard let format = self.audioFormat, sampleRate == self.audioSampleRate, audioInput.isReadyForMoreMediaData else {
            return
        }
        let frameCount = samples.count / 2
        guard frameCount > 0 else {
            return
        }
        var blockBuffer: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: samples.count, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: samples.count, flags: 0, blockBufferOut: &blockBuffer) == noErr, let blockBuffer else {
            return
        }
        let copied = samples.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else {
                return -1
            }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: samples.count)
        }
        guard copied == noErr else {
            return
        }
        let time = CMTime(value: self.audioFramesWritten, timescale: CMTimeScale(sampleRate))
        var sampleBuffer: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: blockBuffer, formatDescription: format, sampleCount: frameCount, presentationTimeStamp: time, packetDescriptions: nil, sampleBufferOut: &sampleBuffer) == noErr, let sampleBuffer else {
            return
        }
        if audioInput.append(sampleBuffer) {
            self.audioFramesWritten += Int64(frameCount)
        }
    }

    private func startWriter() {
        try? FileManager.default.createDirectory(at: VGCallRecordings.directory, withIntermediateDirectories: true)
        VGCallRecordings.protectDirectory()
        guard let writer = try? AVAssetWriter(outputURL: self.url, fileType: .mp4) else {
            self.failed = true
            return
        }
        let size = VGVideoCallRecorder.canvas
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 2_000_000,
                AVVideoExpectedSourceFrameRateKey: Int(VGVideoCallRecorder.framesPerSecond)
            ] as [String: Any]
        ])
        videoInput.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height)
        ])
        // Call audio comes at 48 kHz from the audio device; a different rate shows up on the first chunk and is skipped.
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48000.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64000
        ])
        audioInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(videoInput) else {
            self.failed = true
            return
        }
        writer.add(videoInput)
        if writer.canAdd(audioInput) {
            writer.add(audioInput)
            self.audioInput = audioInput
        }
        guard writer.startWriting() else {
            self.failed = true
            return
        }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
        self.videoInput = videoInput
        self.adaptor = adaptor
        self.startHostTime = CACurrentMediaTime()
        self.audioSampleRate = 48000
        var description = AudioStreamBasicDescription(mSampleRate: 48000.0, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked, mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        self.audioFormat = format

        let timer = SwiftSignalKit.Timer(timeout: 1.0 / VGVideoCallRecorder.framesPerSecond, repeat: true, completion: { [weak self] in
            self?.writeVideoFrame()
        }, queue: self.queue)
        self.frameTimer = timer
        timer.start()
        self.writeVideoFrame()
    }

    private func writeVideoFrame() {
        guard let writer = self.writer, writer.status == .writing, let videoInput = self.videoInput, let adaptor = self.adaptor, videoInput.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else {
            return
        }
        let now = CACurrentMediaTime()
        let time = now - self.startHostTime
        guard time > self.lastVideoTime else {
            return
        }
        var pixelBuffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
        guard let pixelBuffer else {
            return
        }
        // A side that sent nothing for a moment has turned its camera off (or the app is in the background).
        let remote = now - self.remoteTime < 1.5 ? self.remoteImage : nil
        let local = now - self.localTime < 1.5 ? self.localImage : nil
        let canvas = CGRect(origin: .zero, size: VGVideoCallRecorder.canvas)
        var composed = CIImage(color: CIColor(red: 0.0, green: 0.0, blue: 0.0)).cropped(to: canvas)
        if let remote {
            composed = VGVideoCallRecorder.fitted(remote, in: canvas).composited(over: composed)
            if let local {
                let width = canvas.width * 0.3
                let height = width * local.extent.height / max(1.0, local.extent.width)
                let corner = CGRect(x: canvas.width - width - 24.0, y: canvas.height - height - 96.0, width: width, height: height)
                composed = VGVideoCallRecorder.fitted(local, in: corner).composited(over: composed)
            }
        } else if let local {
            composed = VGVideoCallRecorder.fitted(local, in: canvas).composited(over: composed)
        }
        self.ciContext.render(composed, to: pixelBuffer, bounds: canvas, colorSpace: self.colorSpace)
        if adaptor.append(pixelBuffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)) {
            self.lastVideoTime = time
        }
    }

    func finish(completion: @escaping (Bool, Double) -> Void) {
        self.frameTimer?.invalidate()
        self.frameTimer = nil
        let startOffset = self.startOffset
        guard let writer = self.writer, writer.status == .writing else {
            if self.writer != nil {
                try? FileManager.default.removeItem(at: self.url)
            }
            completion(false, startOffset)
            return
        }
        let url = self.url
        let duration = self.lastVideoTime
        self.videoInput?.markAsFinished()
        self.audioInput?.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: max(0.0, duration), preferredTimescale: 600))
        writer.finishWriting {
            // Shorter than a second: nothing worth keeping.
            let kept = writer.status == .completed && duration >= 1.0
            if !kept {
                try? FileManager.default.removeItem(at: url)
            }
            completion(kept, startOffset)
        }
    }

    private static func fitted(_ image: CIImage, in rect: CGRect) -> CIImage {
        let extent = image.extent
        guard extent.width > 0.0, extent.height > 0.0 else {
            return image
        }
        let scale = min(rect.width / extent.width, rect.height / extent.height)
        let width = extent.width * scale
        let height = extent.height * scale
        let transform = CGAffineTransform(translationX: rect.midX - width / 2.0, y: rect.midY - height / 2.0).scaledBy(x: scale, y: scale).translatedBy(x: -extent.minX, y: -extent.minY)
        return image.transformed(by: transform)
    }

    private static func normalized(_ image: CIImage) -> CIImage {
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    }

    /// One camera frame, turned upright as the call screen shows it.
    private static func image(_ frame: OngoingGroupCallContext.VideoFrameData) -> CIImage? {
        var image: CIImage?
        switch frame.buffer {
        case let .argb(buffer), let .bgra(buffer), let .native(buffer):
            image = CIImage(cvPixelBuffer: buffer.pixelBuffer)
        case let .nv12(buffer):
            image = VGVideoCallRecorder.biplanarImage(width: buffer.width, height: buffer.height, y: buffer.y, strideY: buffer.strideY, writeUV: { destination, destinationStride, rows in
                buffer.uv.withUnsafeBytes { raw in
                    guard let source = raw.baseAddress else {
                        return
                    }
                    let length = min(destinationStride, buffer.strideUV)
                    for row in 0 ..< rows where row * buffer.strideUV + length <= raw.count {
                        memcpy(destination.advanced(by: row * destinationStride), source.advanced(by: row * buffer.strideUV), length)
                    }
                }
            })
        case let .i420(buffer):
            image = VGVideoCallRecorder.biplanarImage(width: buffer.width, height: buffer.height, y: buffer.y, strideY: buffer.strideY, writeUV: { destination, destinationStride, rows in
                let chromaWidth = (buffer.width + 1) / 2
                buffer.u.withUnsafeBytes { uRaw in
                    buffer.v.withUnsafeBytes { vRaw in
                        guard let u = uRaw.bindMemory(to: UInt8.self).baseAddress, let v = vRaw.bindMemory(to: UInt8.self).baseAddress else {
                            return
                        }
                        let out = destination.assumingMemoryBound(to: UInt8.self)
                        for row in 0 ..< rows {
                            guard row * buffer.strideU + chromaWidth <= uRaw.count, row * buffer.strideV + chromaWidth <= vRaw.count else {
                                break
                            }
                            let line = out.advanced(by: row * destinationStride)
                            for column in 0 ..< min(chromaWidth, destinationStride / 2) {
                                line[column * 2] = u[row * buffer.strideU + column]
                                line[column * 2 + 1] = v[row * buffer.strideV + column]
                            }
                        }
                    }
                }
            })
        }
        guard var result = image else {
            return nil
        }
        switch frame.orientation {
        case .rotation0:
            break
        case .rotation90:
            result = result.oriented(.right)
        case .rotation180:
            result = result.oriented(.down)
        case .rotation270:
            result = result.oriented(.left)
        }
        result = VGVideoCallRecorder.normalized(result)
        if frame.mirrorHorizontally {
            result = VGVideoCallRecorder.normalized(result.transformed(by: CGAffineTransform(scaleX: -1.0, y: 1.0)))
        }
        if frame.mirrorVertically {
            result = VGVideoCallRecorder.normalized(result.transformed(by: CGAffineTransform(scaleX: 1.0, y: -1.0)))
        }
        return result
    }

    /// A software-decoded frame (rare on iPhone) copied into an NV12 pixel buffer.
    private static func biplanarImage(width: Int, height: Int, y: Data, strideY: Int, writeUV: (UnsafeMutableRawPointer, Int, Int) -> Void) -> CIImage? {
        guard width > 0, height > 0 else {
            return nil
        }
        var pixelBuffer: CVPixelBuffer?
        let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes as CFDictionary, &pixelBuffer) == kCVReturnSuccess, let pixelBuffer else {
            return nil
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        }
        if let destination = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) {
            let destinationStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
            let length = min(destinationStride, strideY)
            y.withUnsafeBytes { raw in
                guard let source = raw.baseAddress else {
                    return
                }
                for row in 0 ..< height where row * strideY + length <= raw.count {
                    memcpy(destination.advanced(by: row * destinationStride), source.advanced(by: row * strideY), length)
                }
            }
        }
        if let destination = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 1) {
            writeUV(destination, CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 1), (height + 1) / 2)
        }
        return CIImage(cvPixelBuffer: pixelBuffer)
    }
}
