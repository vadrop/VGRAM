// MARK: VGram — item 247: «Проверить голос». Records 4 seconds from the microphone, changes them the same way a voice
// message would be changed right now (voice changer + voice equalizer) and plays the result. Nothing is sent or kept.
import Foundation
import AVFoundation
import SwiftSignalKit
import SGSimpleSettings

private final class VGVoicePreview: NSObject, AVAudioPlayerDelegate {
    static var current: VGVoicePreview?

    private let status: (String, Bool) -> Void
    private let ru: Bool
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private let sourceURL: URL
    private let resultURL: URL

    init(ru: Bool, status: @escaping (String, Bool) -> Void) {
        self.ru = ru
        self.status = status
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        self.sourceURL = directory.appendingPathComponent("vgram-voice-preview-source.caf")
        self.resultURL = directory.appendingPathComponent("vgram-voice-preview-result.caf")
        super.init()
    }

    func start() {
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            Queue.mainQueue().async {
                guard let self else {
                    return
                }
                if granted {
                    self.record()
                } else {
                    self.finish(self.ru ? "Нет доступа к микрофону" : "No microphone access")
                }
            }
        }
    }

    private func record() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            self.finish(self.ru ? "Микрофон занят" : "The microphone is busy")
            return
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        try? FileManager.default.removeItem(at: self.sourceURL)
        guard let recorder = try? AVAudioRecorder(url: self.sourceURL, settings: settings), recorder.record(forDuration: 4.0) else {
            self.finish(self.ru ? "Не получилось записать" : "Could not record")
            return
        }
        self.recorder = recorder
        self.status(self.ru ? "Говори… 4 секунды" : "Speak… 4 seconds", false)
        Queue.mainQueue().after(4.3, { [weak self] in
            self?.process()
        })
    }

    private func process() {
        self.recorder?.stop()
        self.recorder = nil
        guard let input = try? AVAudioFile(forReading: self.sourceURL, commonFormat: .pcmFormatInt16, interleaved: true) else {
            self.finish(self.ru ? "Не получилось записать" : "Could not record")
            return
        }
        let format = input.processingFormat
        let frames = AVAudioFrameCount(input.length)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), (try? input.read(into: buffer)) != nil, let samples = buffer.int16ChannelData?[0] else {
            self.finish(self.ru ? "Не получилось записать" : "Could not record")
            return
        }
        // The same chain a voice message gets, in the same blocks of 20 ms
        if let params = ForkVoiceChanger.params(for: ForkVoiceChanger.current) {
            let effect = ForkVoiceRecorderEffect(params: params, sampleRate: UInt32(format.sampleRate))
            let block = Int(format.sampleRate / 50.0)
            var offset = 0
            let count = Int(buffer.frameLength)
            while offset < count {
                let length = min(block, count - offset)
                effect.process(samples.advanced(by: offset), count: length)
                offset += length
            }
        }
        try? FileManager.default.removeItem(at: self.resultURL)
        do {
            let output = try AVAudioFile(forWriting: self.resultURL, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            try output.write(from: buffer)
        } catch {
            self.finish(self.ru ? "Не получилось обработать" : "Could not process")
            return
        }
        guard let player = try? AVAudioPlayer(contentsOf: self.resultURL) else {
            self.finish(self.ru ? "Не получилось включить" : "Could not play")
            return
        }
        player.delegate = self
        self.player = player
        player.play()
        self.status(self.ru ? "Так будет звучать голосовое" : "This is how a voice message will sound", false)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        self.finish(self.ru ? "Готово. Можно проверить ещё раз" : "Done. You can try again")
    }

    private func finish(_ text: String) {
        self.status(text, true)
        self.player = nil
        self.recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        try? FileManager.default.removeItem(at: self.sourceURL)
        try? FileManager.default.removeItem(at: self.resultURL)
        VGVoicePreview.current = nil
    }
}

/// Called once when the app starts: lets the equalizer screen (SGSettingsUI) run the preview.
func vgRegisterVoicePreview(isRussian: @escaping () -> Bool) {
    if VGEqualizer.voicePreview != nil {
        return
    }
    VGEqualizer.voicePreview = { status in
        if VGVoicePreview.current != nil {
            return
        }
        let preview = VGVoicePreview(ru: isRussian(), status: status)
        VGVoicePreview.current = preview
        preview.start()
    }
}
