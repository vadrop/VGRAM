import Foundation
import AVFAudio
import SwiftSignalKit
import TelegramCore
import UserNotifications

enum AyuGramNotificationSound {
    case silent
    case system
    case file(URL)

    private static let queue = Queue(name: "AyuGram.NotificationSound", qos: .utility)

    var notificationSound: UNNotificationSound? {
        switch self {
        case .silent:
            return nil
        case .system:
            return .default
        case let .file(url):
            return UNNotificationSound(named: UNNotificationSoundName(rawValue: url.lastPathComponent))
        }
    }

    static func prepareSelectedSounds(account: Account) -> Disposable {
        let settings = TelegramEngine(account: account).data.subscribe(TelegramEngine.EngineData.Item.NotificationSettings.Global())
        return (settings
        |> map { settings -> [PeerMessageSound] in
            var result: [PeerMessageSound] = []
            for category in [settings.privateChats, settings.groupChats, settings.channels] where category.enabled {
                let sound = category.sound._asMessageSound()
                if sound != .none && !result.contains(sound) {
                    result.append(sound)
                }
            }
            return result
        }
        |> distinctUntilChanged
        |> mapToSignal { [weak account] sounds -> Signal<[AyuGramNotificationSound], NoError> in
            guard let account else { return .complete() }
            return combineLatest(sounds.map { resolve(account: account, sound: $0, timeoutInterval: 20.0) })
        }).startStrict()
    }

    static func resolve(account: Account, sound: PeerMessageSound, timeoutInterval: Double = 1.2) -> Signal<AyuGramNotificationSound, NoError> {
        guard let fileId = sound.notificationFileId else { return .single(.silent) }
        let engine = TelegramEngine(account: account)
        let accountId = account.id.int64
        return Signal<Int64, NoError>.single(fileId)
        |> deliverOn(queue)
        |> mapToSignal { fileId -> Signal<AyuGramNotificationSound, NoError> in
            guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else { return .single(.system) }
            let directory = library.appendingPathComponent("Sounds", isDirectory: true)
            let destination = directory.appendingPathComponent("ayu-\(accountId)-\(fileId).caf")
            if FileManager.default.fileExists(atPath: destination.path) {
                return .single(.file(destination))
            }
            return engine.peers.notificationSoundList()
            |> filter { $0 != nil }
            |> take(1)
            |> mapToSignal { list -> Signal<AyuGramNotificationSound, NoError> in
                guard let file = list?.sounds.first(where: { $0.file.fileId.id == fileId })?.file else { return .single(.system) }
                return resourcePath(engine: engine, file: file)
                |> deliverOn(queue)
                |> map { path -> AyuGramNotificationSound in
                    if FileManager.default.fileExists(atPath: destination.path) {
                        return .file(destination)
                    }
                    do {
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                        let ext = file.mimeType == "audio/mp4" || file.mimeType == "audio/x-m4a" ? "m4a" : "mp3"
                        guard try render(engine: engine, storagePath: path, fileExtension: ext, destination: destination) else { return .system }
                        return .file(destination)
                    } catch {
                        return .system
                    }
                }
            }
        }
        |> timeout(timeoutInterval, queue: Queue.mainQueue(), alternate: .single(.system))
        |> take(1)
        |> deliverOnMainQueue
    }

    private static func resourcePath(engine: TelegramEngine, file: TelegramMediaFile) -> Signal<String, NoError> {
        let resource = EngineMediaResource(file.resource)
        if let path = engine.resources.completedResourceStoragePath(id: resource.id) {
            return .single(path)
        }
        return Signal { subscriber in
            let fetch = engine.resources.fetch(reference: .soundList(resource: file.resource), userLocation: .other, userContentType: .file).start()
            let data = (engine.resources.data(resource: resource)
            |> filter { $0.isComplete }
            |> take(1)).start(next: { value in
                subscriber.putNext(value.storagePath)
                subscriber.putCompletion()
            })
            return ActionDisposable {
                fetch.dispose()
                data.dispose()
            }
        }
    }

    private static func render(engine: TelegramEngine, storagePath: String, fileExtension: String, destination: URL) throws -> Bool {
        let manager = FileManager.default
        let temporary = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let input = temporary.appendingPathExtension(fileExtension)
        let output = temporary.appendingPathExtension("caf")
        defer {
            try? manager.removeItem(at: input)
            try? manager.removeItem(at: output)
        }
        guard engine.resources.exportResourceContents(storagePath: storagePath, to: input.path, maximumBytes: 5 * 1024 * 1024) else { return false }
        guard try convert(input: input, output: output) else { return false }
        var url = output
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try? url.setResourceValues(flags)
        try manager.moveItem(at: output, to: destination)
        return true
    }

    private static func convert(input: URL, output: URL) throws -> Bool {
        let source = try AVAudioFile(forReading: input)
        let format = source.processingFormat
        guard (8000.0 ... 96000.0).contains(format.sampleRate), (1 ... 2).contains(format.channelCount),
              source.length > 0, Double(source.length) < 30.0 * format.sampleRate,
              let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: format.sampleRate, channels: format.channelCount, interleaved: true),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else { return false }
        let target = try AVAudioFile(forWriting: output, settings: pcm.settings)
        var frames: Int64 = 0
        while frames < source.length {
            try source.read(into: buffer, frameCount: buffer.frameCapacity)
            if buffer.frameLength == 0 { break }
            frames += Int64(buffer.frameLength)
            guard Double(frames) < 30.0 * format.sampleRate else { return false }
            try target.write(from: buffer)
        }
        return frames > 0
    }
}
