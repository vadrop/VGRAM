import Foundation
import UIKit
import AVFoundation
import Speech
import NaturalLanguage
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

/// Languages to translate into (item 288: the language is chosen).
let vgTranslateLanguages: [(code: String, ru: String, en: String)] = [
    ("ru", "Русский", "Russian"), ("en", "Английский", "English"), ("uk", "Украинский", "Ukrainian"), ("be", "Белорусский", "Belarusian"),
    ("kk", "Казахский", "Kazakh"), ("de", "Немецкий", "German"), ("fr", "Французский", "French"), ("es", "Испанский", "Spanish"),
    ("it", "Итальянский", "Italian"), ("pt", "Португальский", "Portuguese"), ("pl", "Польский", "Polish"), ("tr", "Турецкий", "Turkish"),
    ("ar", "Арабский", "Arabic"), ("zh", "Китайский", "Chinese"), ("ja", "Японский", "Japanese"), ("ko", "Корейский", "Korean")
]

/// MARK: VGRAM — item 288: the video's speech is recognised in short pieces, so the first lines show within seconds
/// instead of after the whole video; each piece's lines come to `piece` as soon as they are ready.
/// The language is found from the first piece: it is heard in each likely language (the app's, the phone's, English and
/// what the text itself looks like) and the surest one is kept. Recognition on the phone is tried first; if the phone
/// has no speech model for that language, Apple's server is used instead.
final class VGSubtitleRecognition {
    private var cancelled = false
    private var task: SFSpeechRecognitionTask?
    private var onDeviceFailed = false

    func cancel() {
        self.cancelled = true
        self.task?.cancel()
    }

    private struct Heard {
        let segments: [SFTranscriptionSegment]
        let error: Error?

        var text: String {
            return self.segments.map { $0.substring }.joined(separator: " ")
        }

        var score: Double {
            if self.segments.isEmpty {
                return -1.0
            }
            let confidences = self.segments.map { Double($0.confidence) }
            return confidences.reduce(0.0, +) / Double(confidences.count)
        }
    }

    /// One piece of audio heard by one recogniser; on the phone first, then on the server if the phone can't.
    private func hear(_ url: URL, recognizer: SFSpeechRecognizer, completion: @escaping (Heard) -> Void) {
        let useDevice = recognizer.supportsOnDeviceRecognition && !self.onDeviceFailed
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = useDevice
        var handled = false
        self.task = recognizer.recognitionTask(with: request, resultHandler: { [weak self] result, error in
            if handled {
                return
            }
            if let result, result.isFinal {
                handled = true
                completion(Heard(segments: result.bestTranscription.segments, error: nil))
            } else if let error {
                handled = true
                guard let self, !self.cancelled else {
                    completion(Heard(segments: [], error: error))
                    return
                }
                let nsError = error as NSError
                // "No speech" is an answer, not a failure of the phone's model
                let noSpeech = nsError.code == 1110 || nsError.code == 203
                if useDevice && !noSpeech {
                    self.onDeviceFailed = true
                    self.hear(url, recognizer: recognizer, completion: completion)
                } else {
                    completion(Heard(segments: [], error: noSpeech ? nil : error))
                }
            }
        })
    }

    private static func recognizer(language: String) -> SFSpeechRecognizer? {
        let supported = SFSpeechRecognizer.supportedLocales()
        let preferred = Locale.preferredLanguages.map { $0.replacingOccurrences(of: "_", with: "-") }
        var locale: Locale?
        for identifier in preferred where identifier.lowercased().hasPrefix(language + "-") {
            if let match = supported.first(where: { $0.identifier.replacingOccurrences(of: "_", with: "-").lowercased() == identifier.lowercased() }) {
                locale = match
                break
            }
        }
        if locale == nil {
            let defaults: [String: String] = ["en": "en-US", "ru": "ru-RU", "es": "es-ES", "pt": "pt-BR", "fr": "fr-FR", "de": "de-DE", "zh": "zh-CN", "ar": "ar-SA", "uk": "uk-UA", "it": "it-IT", "tr": "tr-TR", "ja": "ja-JP", "ko": "ko-KR"]
            if let identifier = defaults[language], let match = supported.first(where: { $0.identifier.replacingOccurrences(of: "_", with: "-") == identifier }) {
                locale = match
            } else {
                locale = supported.sorted(by: { $0.identifier < $1.identifier }).first(where: { $0.identifier.lowercased().hasPrefix(language + "-") || $0.identifier.lowercased().hasPrefix(language + "_") })
            }
        }
        guard let locale, let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            return nil
        }
        return recognizer
    }

    private static func language(of text: String) -> String? {
        let detector = NLLanguageRecognizer()
        detector.processString(text)
        guard let best = detector.languageHypotheses(withMaximum: 1).first, best.value > 0.5 else {
            return nil
        }
        return String(best.key.rawValue.prefix(2))
    }

    /// Hears the first piece in each likely language and keeps the surest; `done` gets the recogniser and its lines.
    private func detect(_ url: URL, appLanguage: String, done: @escaping (SFSpeechRecognizer?, Heard) -> Void) {
        var languages: [String] = []
        for code in [appLanguage] + Locale.preferredLanguages.map({ String($0.prefix(2)) }) + ["en"] {
            if !languages.contains(code) && languages.count < 3 {
                languages.append(code)
            }
        }
        var tried: [(SFSpeechRecognizer, Heard, String)] = []
        func pick() {
            var best: (SFSpeechRecognizer, Heard)?
            var bestScore = -2.0
            for (recognizer, heard, language) in tried {
                var score = heard.score
                if !heard.segments.isEmpty, VGSubtitleRecognition.language(of: heard.text) == language {
                    score += 0.35
                }
                if score > bestScore {
                    bestScore = score
                    best = (recognizer, heard)
                }
            }
            if let best {
                done(best.0, best.1)
            } else {
                done(nil, Heard(segments: [], error: nil))
            }
        }
        func next(_ index: Int, extraChecked: Bool) {
            if self.cancelled {
                return
            }
            if index >= languages.count {
                // The text heard may show yet another language (a Spanish video heard as English reads as Spanish)
                if !extraChecked, let surest = tried.max(by: { $0.1.score < $1.1.score }), !surest.1.segments.isEmpty, let other = VGSubtitleRecognition.language(of: surest.1.text), !languages.contains(other) {
                    languages.append(other)
                    next(index, extraChecked: true)
                } else {
                    pick()
                }
                return
            }
            let language = languages[index]
            guard let recognizer = VGSubtitleRecognition.recognizer(language: language) else {
                next(index + 1, extraChecked: extraChecked)
                return
            }
            self.hear(url, recognizer: recognizer, completion: { heard in
                tried.append((recognizer, heard, language))
                // A sure answer in the first language needs no more listening
                if index == 0 && heard.score > 0.75 && VGSubtitleRecognition.language(of: heard.text) == language {
                    pick()
                } else {
                    next(index + 1, extraChecked: extraChecked)
                }
            })
        }
        next(0, extraChecked: false)
    }

    func start(videoPath: String, appLanguage: String, piece: @escaping ([VGSubtitleLine]) -> Void, finished: @escaping (String?) -> Void) {
        let main: (@escaping () -> Void) -> Void = { f in
            DispatchQueue.main.async(execute: f)
        }
        let ru = appLanguage == "ru"
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard let self, !self.cancelled else {
                return
            }
            guard status == .authorized else {
                main { finished(ru ? "Нет доступа к распознаванию речи: разреши его в Настройках iOS → VGRAM" : "No access to speech recognition: allow it in iOS Settings → VGRAM") }
                return
            }
            let source = URL(fileURLWithPath: videoPath)
            let videoUrl = FileManager.default.temporaryDirectory.appendingPathComponent("vg-sub-\(Int64.random(in: 1 ... Int64.max)).mp4")
            guard (try? FileManager.default.linkItem(at: source, to: videoUrl)) != nil || (try? FileManager.default.copyItem(at: source, to: videoUrl)) != nil else {
                main { finished(ru ? "Не удалось открыть видео" : "Couldn't open the video") }
                return
            }
            let asset = AVURLAsset(url: videoUrl)
            let duration = CMTimeGetSeconds(asset.duration)
            guard duration.isFinite, duration > 0.0, !asset.tracks(withMediaType: .audio).isEmpty else {
                try? FileManager.default.removeItem(at: videoUrl)
                main { finished(ru ? "В видео нет звука" : "The video has no sound") }
                return
            }
            let pieceLength: Double = 15.0
            var found = false
            var lastError: Error?
            var recognizer: SFSpeechRecognizer?
            func deliver(_ heard: Heard, from start: Double) {
                if let error = heard.error {
                    lastError = error
                }
                let lines = vgSubtitleLines(heard.segments).map { VGSubtitleLine(start: $0.start + start, end: $0.end + start, text: $0.text) }
                if !lines.isEmpty {
                    found = true
                    main { piece(lines) }
                }
            }
            func end() {
                try? FileManager.default.removeItem(at: videoUrl)
                if found {
                    main { finished(nil) }
                } else if let lastError {
                    let code = (lastError as NSError).code
                    let dictationOff = code == 1700 || code == 1101 || code == 201
                    let text: String
                    if dictationOff {
                        text = ru ? "Включи Диктовку: Настройки iOS → Основные → Клавиатура → Диктовка" : "Turn on Dictation: iOS Settings → General → Keyboard → Dictation"
                    } else {
                        text = (ru ? "Речь не распознана: " : "Speech not recognised: ") + lastError.localizedDescription
                    }
                    main { finished(text) }
                } else {
                    main { finished(ru ? "В видео не слышно речи" : "No speech in the video") }
                }
            }
            func run(from start: Double) {
                if self.cancelled {
                    try? FileManager.default.removeItem(at: videoUrl)
                    return
                }
                if start >= duration {
                    end()
                    return
                }
                guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                    try? FileManager.default.removeItem(at: videoUrl)
                    main { finished(ru ? "Не удалось достать звук из видео" : "Couldn't read the video's sound") }
                    return
                }
                let audioUrl = FileManager.default.temporaryDirectory.appendingPathComponent("vg-sub-\(Int64.random(in: 1 ... Int64.max)).m4a")
                export.outputURL = audioUrl
                export.outputFileType = .m4a
                export.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: min(pieceLength, duration - start), preferredTimescale: 600))
                export.exportAsynchronously {
                    guard export.status == .completed, !self.cancelled else {
                        try? FileManager.default.removeItem(at: audioUrl)
                        if start == 0.0 && export.status != .completed && !self.cancelled {
                            try? FileManager.default.removeItem(at: videoUrl)
                            main { finished(ru ? "Не удалось достать звук из видео" : "Couldn't read the video's sound") }
                        } else {
                            run(from: start + pieceLength)
                        }
                        return
                    }
                    if let recognizer {
                        self.hear(audioUrl, recognizer: recognizer, completion: { heard in
                            try? FileManager.default.removeItem(at: audioUrl)
                            deliver(heard, from: start)
                            run(from: start + pieceLength)
                        })
                    } else {
                        self.detect(audioUrl, appLanguage: appLanguage, done: { chosen, heard in
                            try? FileManager.default.removeItem(at: audioUrl)
                            guard let chosen else {
                                try? FileManager.default.removeItem(at: videoUrl)
                                main { finished(ru ? "Распознавание речи сейчас недоступно: проверь, что Диктовка включена" : "Speech recognition is unavailable: check that Dictation is on") }
                                return
                            }
                            recognizer = chosen
                            deliver(heard, from: start)
                            run(from: start + pieceLength)
                        })
                    }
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

/// Translates the lines at `indices` (in batches of 30, each line on its own) and hands back the translations by index.
func vgTranslateSubtitles(context: AccountContext, lines: [VGSubtitleLine], indices: [Int], toLang: String, completion: @escaping ([Int: String]) -> Void) -> Disposable {
    let disposables = DisposableSet()
    var start = 0
    while start < indices.count {
        let batch = Array(indices[start ..< min(indices.count, start + 30)])
        start += 30
        let texts = batch.map { (lines[$0].text, [MessageTextEntity]()) }
        disposables.add((context.engine.messages.translate(texts: texts, toLang: toLang)
        |> deliverOnMainQueue).start(next: { result in
            var translated: [Int: String] = [:]
            for (i, item) in result.enumerated() where i < batch.count && !item.0.isEmpty {
                translated[batch[i]] = item.0
            }
            completion(translated)
        }, error: { _ in
        }))
    }
    return disposables
}

/// The line under the video, white on a dark pill, like YouTube's captions. It keeps the heard lines; a translation,
/// when asked for, is shown in their place line by line.
final class VGSubtitlesView: UIView {
    private let label = UILabel()
    private let background = UIView()
    private var message: String?
    private var lastTime: Double = 0.0
    var lines: [VGSubtitleLine] = []
    var translations: [Int: String] = [:]
    var showsTranslation = false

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

    /// A status line ("Распознаю речь…"); an empty one goes back to the subtitles.
    func showMessage(_ text: String) {
        self.message = text.isEmpty ? nil : text
        self.update(time: self.lastTime)
    }

    func update(time: Double) {
        self.lastTime = time
        var text = self.message
        if text == nil, let index = self.lines.firstIndex(where: { time >= $0.start && time <= $0.end }) {
            if self.showsTranslation, let translated = self.translations[index] {
                text = translated
            } else {
                text = self.lines[index].text
            }
        }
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
