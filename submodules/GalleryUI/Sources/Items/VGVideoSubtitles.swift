import Foundation
import UIKit
import AVFoundation
import Speech
import SwiftSignalKit
import TelegramCore
import AccountContext

// MARK: VGRAM — item 288: subtitles for any video, like on YouTube. The speech is recognised on the phone from the
// video's sound; the lines can be translated into the app's language with Telegram's translator.

struct VGSubtitleLine {
    let start: Double
    let end: Double
    var text: String
}

/// Recognises the speech in a video file and splits it into short timed lines.
func vgRecognizeSubtitles(videoPath: String, completion: @escaping ([VGSubtitleLine]?, String?) -> Void) {
    let finish: ([VGSubtitleLine]?, String?) -> Void = { lines, error in
        DispatchQueue.main.async {
            completion(lines, error)
        }
    }
    SFSpeechRecognizer.requestAuthorization { status in
        guard status == .authorized else {
            finish(nil, "Нет доступа к распознаванию речи: разреши его в Настройках iOS")
            return
        }
        // The recogniser reads audio files: the video's sound is copied out first
        let source = URL(fileURLWithPath: videoPath)
        let videoUrl = FileManager.default.temporaryDirectory.appendingPathComponent("vg-sub-\(Int64.random(in: 1 ... Int64.max)).mp4")
        try? FileManager.default.removeItem(at: videoUrl)
        guard (try? FileManager.default.linkItem(at: source, to: videoUrl)) != nil || (try? FileManager.default.copyItem(at: source, to: videoUrl)) != nil else {
            finish(nil, "Не удалось открыть видео")
            return
        }
        let asset = AVURLAsset(url: videoUrl)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            finish(nil, "В видео нет звука")
            return
        }
        let audioUrl = FileManager.default.temporaryDirectory.appendingPathComponent("vg-sub-\(Int64.random(in: 1 ... Int64.max)).m4a")
        export.outputURL = audioUrl
        export.outputFileType = .m4a
        export.exportAsynchronously {
            try? FileManager.default.removeItem(at: videoUrl)
            guard export.status == .completed else {
                finish(nil, "В видео нет звука")
                return
            }
            let recognizer = SFSpeechRecognizer(locale: Locale(identifier: Locale.preferredLanguages.first ?? "ru-RU")) ?? SFSpeechRecognizer()
            guard let recognizer, recognizer.isAvailable else {
                try? FileManager.default.removeItem(at: audioUrl)
                finish(nil, "Распознавание речи сейчас недоступно")
                return
            }
            let request = SFSpeechURLRecognitionRequest(url: audioUrl)
            request.shouldReportPartialResults = false
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            vgSubtitleTask = recognizer.recognitionTask(with: request, resultHandler: { result, error in
                if let result, result.isFinal {
                    try? FileManager.default.removeItem(at: audioUrl)
                    finish(vgSubtitleLines(result.bestTranscription.segments), nil)
                    vgSubtitleTask = nil
                } else if error != nil {
                    try? FileManager.default.removeItem(at: audioUrl)
                    finish(nil, "Речь в видео не распознана")
                    vgSubtitleTask = nil
                }
            })
        }
    }
}

private var vgSubtitleTask: SFSpeechRecognitionTask?

/// Languages to translate into (item 288: the language is chosen).
let vgTranslateLanguages: [(code: String, ru: String, en: String)] = [
    ("ru", "Русский", "Russian"), ("en", "Английский", "English"), ("uk", "Украинский", "Ukrainian"), ("be", "Белорусский", "Belarusian"),
    ("kk", "Казахский", "Kazakh"), ("de", "Немецкий", "German"), ("fr", "Французский", "French"), ("es", "Испанский", "Spanish"),
    ("it", "Итальянский", "Italian"), ("pt", "Португальский", "Portuguese"), ("pl", "Польский", "Polish"), ("tr", "Турецкий", "Turkish"),
    ("ar", "Арабский", "Arabic"), ("zh", "Китайский", "Chinese"), ("ja", "Японский", "Japanese"), ("ko", "Корейский", "Korean")
]

/// MARK: VGRAM — item 288: the video's speech is recognised in short pieces, so the first lines show within seconds
/// instead of after the whole video; each piece's lines come to `piece` as soon as they are ready.
final class VGSubtitleRecognition {
    private var cancelled = false
    private var task: SFSpeechRecognitionTask?

    func cancel() {
        self.cancelled = true
        self.task?.cancel()
    }

    func start(videoPath: String, piece: @escaping ([VGSubtitleLine]) -> Void, finished: @escaping (String?) -> Void) {
        let main: (@escaping () -> Void) -> Void = { f in
            DispatchQueue.main.async(execute: f)
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard let self, !self.cancelled else {
                return
            }
            guard status == .authorized else {
                main { finished("Нет доступа к распознаванию речи: разреши его в Настройках iOS") }
                return
            }
            let source = URL(fileURLWithPath: videoPath)
            let videoUrl = FileManager.default.temporaryDirectory.appendingPathComponent("vg-sub-\(Int64.random(in: 1 ... Int64.max)).mp4")
            guard (try? FileManager.default.linkItem(at: source, to: videoUrl)) != nil || (try? FileManager.default.copyItem(at: source, to: videoUrl)) != nil else {
                main { finished("Не удалось открыть видео") }
                return
            }
            let asset = AVURLAsset(url: videoUrl)
            let duration = CMTimeGetSeconds(asset.duration)
            guard duration.isFinite, duration > 0.0 else {
                try? FileManager.default.removeItem(at: videoUrl)
                main { finished("В видео нет звука") }
                return
            }
            let recognizer = SFSpeechRecognizer(locale: Locale(identifier: Locale.preferredLanguages.first ?? "ru-RU")) ?? SFSpeechRecognizer()
            guard let recognizer, recognizer.isAvailable else {
                try? FileManager.default.removeItem(at: videoUrl)
                main { finished("Распознавание речи сейчас недоступно") }
                return
            }
            let pieceLength: Double = 20.0
            var found = false
            func run(from start: Double) {
                if self.cancelled || start >= duration {
                    try? FileManager.default.removeItem(at: videoUrl)
                    main { finished(found ? nil : "Речь в видео не распознана") }
                    return
                }
                guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                    try? FileManager.default.removeItem(at: videoUrl)
                    main { finished("В видео нет звука") }
                    return
                }
                let audioUrl = FileManager.default.temporaryDirectory.appendingPathComponent("vg-sub-\(Int64.random(in: 1 ... Int64.max)).m4a")
                export.outputURL = audioUrl
                export.outputFileType = .m4a
                export.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: min(pieceLength, duration - start), preferredTimescale: 600))
                export.exportAsynchronously {
                    guard export.status == .completed, !self.cancelled else {
                        try? FileManager.default.removeItem(at: audioUrl)
                        if start == 0.0 && export.status != .completed {
                            try? FileManager.default.removeItem(at: videoUrl)
                            main { finished("В видео нет звука") }
                        } else {
                            run(from: start + pieceLength)
                        }
                        return
                    }
                    let request = SFSpeechURLRecognitionRequest(url: audioUrl)
                    request.shouldReportPartialResults = false
                    if recognizer.supportsOnDeviceRecognition {
                        request.requiresOnDeviceRecognition = true
                    }
                    var handled = false
                    self.task = recognizer.recognitionTask(with: request, resultHandler: { result, error in
                        if handled {
                            return
                        }
                        if let result, result.isFinal {
                            handled = true
                            try? FileManager.default.removeItem(at: audioUrl)
                            let lines = vgSubtitleLines(result.bestTranscription.segments).map { VGSubtitleLine(start: $0.start + start, end: $0.end + start, text: $0.text) }
                            if !lines.isEmpty {
                                found = true
                                main { piece(lines) }
                            }
                            run(from: start + pieceLength)
                        } else if error != nil {
                            handled = true
                            try? FileManager.default.removeItem(at: audioUrl)
                            run(from: start + pieceLength)
                        }
                    })
                }
            }
            run(from: 0.0)
        }
    }
}

/// Words become lines of up to about seven words or four seconds; a pause starts a new line.
private func vgSubtitleLines(_ segments: [SFTranscriptionSegment]) -> [VGSubtitleLine] {
    var lines: [VGSubtitleLine] = []
    var words: [String] = []
    var start: Double = 0.0
    var end: Double = 0.0
    for segment in segments {
        let gap = segment.timestamp - end
        if !words.isEmpty && (words.count >= 7 || segment.timestamp + segment.duration - start > 4.0 || gap > 1.2) {
            lines.append(VGSubtitleLine(start: start, end: end + 0.4, text: words.joined(separator: " ")))
            words = []
        }
        if words.isEmpty {
            start = segment.timestamp
        }
        words.append(segment.substring)
        end = segment.timestamp + segment.duration
    }
    if !words.isEmpty {
        lines.append(VGSubtitleLine(start: start, end: end + 0.6, text: words.joined(separator: " ")))
    }
    return lines
}

/// Translates all lines in one request; keeps the originals if the translation comes back with another line count.
func vgTranslateSubtitles(context: AccountContext, lines: [VGSubtitleLine], toLang: String, completion: @escaping ([VGSubtitleLine]) -> Void) -> Disposable {
    let text = lines.map { $0.text }.joined(separator: "\n")
    return (context.engine.messages.translate(text: text, toLang: toLang)
    |> deliverOnMainQueue).start(next: { result in
        guard let translated = result?.0 else {
            completion(lines)
            return
        }
        let parts = translated.components(separatedBy: "\n")
        guard parts.count == lines.count else {
            completion(lines)
            return
        }
        var updated = lines
        for i in 0 ..< updated.count {
            updated[i].text = parts[i]
        }
        completion(updated)
    }, error: { _ in
        completion(lines)
    })
}

/// The line under the video, white on a dark pill, like YouTube's captions.
final class VGSubtitlesView: UIView {
    private let label = UILabel()
    private let background = UIView()
    var lines: [VGSubtitleLine] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.background.backgroundColor = UIColor(white: 0.0, alpha: 0.65)
        self.background.layer.cornerRadius = 8.0
        self.addSubview(self.background)
        self.label.textColor = .white
        self.label.font = .systemFont(ofSize: 18.0, weight: .semibold)
        self.label.numberOfLines = 3
        self.label.textAlignment = .center
        self.addSubview(self.label)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    func showMessage(_ text: String) {
        self.label.text = text
        self.setNeedsLayout()
    }

    func update(time: Double) {
        let text = self.lines.first(where: { time >= $0.start && time <= $0.end })?.text
        if self.label.text != text {
            self.label.text = text
            self.setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let maxWidth = self.bounds.width - 40.0
        guard let text = self.label.text, !text.isEmpty else {
            self.label.isHidden = true
            self.background.isHidden = true
            return
        }
        self.label.isHidden = false
        self.background.isHidden = false
        let size = self.label.sizeThatFits(CGSize(width: maxWidth, height: 200.0))
        let labelFrame = CGRect(x: floor((self.bounds.width - size.width) / 2.0), y: self.bounds.height - size.height - 8.0, width: size.width, height: size.height)
        self.label.frame = labelFrame
        self.background.frame = labelFrame.insetBy(dx: -8.0, dy: -4.0)
    }
}
