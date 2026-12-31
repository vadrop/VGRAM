import Foundation
import AVFoundation
import Speech
import SwiftSignalKit
import AccountContext
import OpusBinding
import AudioWaveform
import SGSimpleSettings

public enum AyuGramVoiceNotice: Equatable {
    case bleeped(Int)
    case bleepUnavailable(String)
    case bleepNotAllowed
    case bleepFailed
}

private final class AyuGramVoiceCacheEntry {
    let settings: AyuGramVoiceEffectsSettings
    let input: Data
    let output: Data
    let waveform: Data?
    var notice: AyuGramVoiceNotice?

    init(settings: AyuGramVoiceEffectsSettings, input: Data, output: Data, waveform: Data?, notice: AyuGramVoiceNotice?) {
        self.settings = settings
        self.input = input
        self.output = output
        self.waveform = waveform
        self.notice = notice
    }
}

private struct AyuGramBleepResult {
    let ranges: [Range<Double>]
    let notice: AyuGramVoiceNotice?
}

public enum AyuGramVoiceEffects {
    private static let sampleRate: Double = 48000.0
    private static let frameSamples = 960
    private static let queue = Queue(name: "AyuGramVoiceEffects", qos: .userInitiated)
    private static let lock = NSLock()
    private static var entries: [AyuGramVoiceCacheEntry] = []

    public static var isActive: Bool {
        return AyuGramVoiceEffectsSettings.current.isActive
    }

    public static var previewsBeforeSending: Bool {
        let settings = AyuGramVoiceEffectsSettings.current
        return settings.isActive && settings.previewBeforeSending
    }

    public static func rawFileId(for fileId: Int64) -> Int64 {
        return fileId ^ 0x4179_7556_6F69_6365
    }

    public static func rawData(forProcessed data: Data) -> Data? {
        lock.lock()
        defer {
            lock.unlock()
        }
        return entries.first(where: { $0.output == data })?.input
    }

    public static func takeNotice(forProcessed data: Data) -> AyuGramVoiceNotice? {
        lock.lock()
        defer {
            lock.unlock()
        }
        guard let entry = entries.first(where: { $0.output == data }) else {
            return nil
        }
        let notice = entry.notice
        entry.notice = nil
        return notice
    }

    private static func cached(input: Data, settings: AyuGramVoiceEffectsSettings) -> AyuGramVoiceCacheEntry? {
        lock.lock()
        defer {
            lock.unlock()
        }
        return entries.first(where: { $0.settings == settings && $0.input == input })
    }

    private static func store(_ entry: AyuGramVoiceCacheEntry) {
        lock.lock()
        entries.removeAll(where: { $0.input == entry.input })
        entries.insert(entry, at: 0)
        if entries.count > 4 {
            entries.removeLast(entries.count - 4)
        }
        lock.unlock()
    }

    public static func apply(_ signal: Signal<RecordedAudioData?, NoError>) -> Signal<RecordedAudioData?, NoError> {
        return signal
        |> mapToSignal { data -> Signal<RecordedAudioData?, NoError> in
            guard let data else {
                return .single(nil)
            }
            return apply(data)
            |> map(Optional.init)
        }
    }

    public static func apply(_ data: RecordedAudioData) -> Signal<RecordedAudioData, NoError> {
        let settings = AyuGramVoiceEffectsSettings.current
        if !settings.isActive || data.compressedData.isEmpty {
            return .single(data)
        }
        func result(_ entry: AyuGramVoiceCacheEntry) -> RecordedAudioData {
            return RecordedAudioData(compressedData: entry.output, resumeData: data.resumeData, duration: data.duration, waveform: entry.waveform ?? data.waveform, trimRange: data.trimRange)
        }
        if let entry = cached(input: data.compressedData, settings: settings) {
            return .single(result(entry))
        }
        return Signal { subscriber in
            let disposable = MetaDisposable()
            queue.async {
                guard let samples = decode(data.compressedData) else {
                    subscriber.putNext(data)
                    subscriber.putCompletion()
                    return
                }
                let finish: (AyuGramBleepResult) -> Void = { bleep in
                    queue.async {
                        guard let entry = render(samples: samples, settings: settings, input: data.compressedData, bleep: bleep) else {
                            subscriber.putNext(data)
                            subscriber.putCompletion()
                            return
                        }
                        store(entry)
                        subscriber.putNext(result(entry))
                        subscriber.putCompletion()
                    }
                }
                if settings.bleep {
                    disposable.set(AyuGramProfanity.detect(samples: samples, sampleRate: sampleRate, settings: settings).start(next: { bleep in
                        finish(bleep)
                    }))
                } else {
                    finish(AyuGramBleepResult(ranges: [], notice: nil))
                }
            }
            return disposable
        }
    }

    private static func render(samples: [Float], settings: AyuGramVoiceEffectsSettings, input: Data, bleep: AyuGramBleepResult) -> AyuGramVoiceCacheEntry? {
        var output = samples
        let preset = settings.voicePreset
        if preset != .off, let shifted = pitchShift(output, cents: preset.cents) {
            output = shifted
        }
        if settings.hasEqualizer {
            applyEqualizer(&output, bands: settings.bands)
        }
        if settings.robot {
            applyRobot(&output)
        }
        if !bleep.ranges.isEmpty {
            applyBleep(&output, ranges: bleep.ranges)
        }
        limit(&output)
        guard let encoded = encode(output) else {
            return nil
        }
        return AyuGramVoiceCacheEntry(settings: settings, input: input, output: encoded, waveform: makeWaveform(output), notice: bleep.notice)
    }

    private static func decode(_ data: Data) -> [Float]? {
        let path = NSTemporaryDirectory() + "ayuvfx-\(UInt64.random(in: 0 ... UInt64.max)).ogg"
        do {
            try data.write(to: URL(fileURLWithPath: path))
        } catch {
            return nil
        }
        defer {
            try? FileManager.default.removeItem(atPath: path)
        }
        guard let reader = OggOpusReader(path: path) else {
            return nil
        }
        let capacity = 5760 * 2
        var buffer = [Int16](repeating: 0, count: capacity)
        var result: [Float] = []
        while true {
            let frames = buffer.withUnsafeMutableBytes { raw -> Int32 in
                return reader.readStereo(raw.baseAddress!, bufSize: Int32(capacity))
            }
            if frames < 0 {
                return nil
            }
            if frames == 0 {
                break
            }
            for i in 0 ..< Int(frames) {
                result.append((Float(buffer[i * 2]) + Float(buffer[i * 2 + 1])) * (0.5 / 32768.0))
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func encode(_ samples: [Float]) -> Data? {
        let dataItem = TGDataItem()
        let writer = TGOggOpusWriter()
        if !writer.begin(with: dataItem) {
            return nil
        }
        var frame = [Int16](repeating: 0, count: frameSamples)
        var offset = 0
        while offset < samples.count {
            let count = min(frameSamples, samples.count - offset)
            for i in 0 ..< frameSamples {
                if i < count {
                    let value = max(-1.0, min(1.0, samples[offset + i]))
                    frame[i] = Int16(value * 32767.0)
                } else {
                    frame[i] = 0
                }
            }
            let written = frame.withUnsafeMutableBytes { raw -> Bool in
                return writer.writeFrame(raw.baseAddress!.assumingMemoryBound(to: UInt8.self), frameByteCount: UInt(frameSamples * 2))
            }
            if !written {
                return nil
            }
            offset += count
        }
        if !writer.writeFrame(nil, frameByteCount: 0) {
            return nil
        }
        guard let data = dataItem.data(), !data.isEmpty else {
            return nil
        }
        return data
    }

    private static func makeWaveform(_ samples: [Float]) -> Data? {
        if samples.isEmpty {
            return nil
        }
        var bins = [Int16](repeating: 0, count: 100)
        for i in 0 ..< samples.count {
            let index = min(99, i * 100 / samples.count)
            let value = Int16(min(32767.0, abs(samples[i]) * 32767.0))
            if bins[index] < value {
                bins[index] = value
            }
        }
        var sum: Int64 = 0
        for value in bins {
            sum += Int64(value)
        }
        var peak = UInt16(clamping: Int64(Double(sum) * 1.8 / 100.0))
        if peak < 2500 {
            peak = 2500
        }
        var scaled = Data(count: 200)
        scaled.withUnsafeMutableBytes { raw -> Void in
            let pointer = raw.baseAddress!.assumingMemoryBound(to: Int16.self)
            for i in 0 ..< 100 {
                let clipped = min(Int64(bins[i]), Int64(peak))
                pointer[i] = Int16(clamping: min(31, clipped * 31 / Int64(peak)))
            }
        }
        return AudioWaveform(samples: scaled, peak: 31).makeBitstream()
    }

    /// Render the trimmed preview once, preserving pitch. Never fall back to sending
    /// the unmodified recording when the offline audio engine fails.
    public static func renderVoice(path: String, rate: Double, trim: Range<Double>?) -> Signal<(Data, Data, Double)?, NoError> {
        return Signal { subscriber in
            queue.async {
                let result: (Data, Data, Double)? = autoreleasepool {
                    guard [1.5, 2.0, 3.0].contains(rate),
                          let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                          let samples = decode(data) else { return nil }
                    let start = max(0, Int((trim?.lowerBound ?? 0) * sampleRate))
                    let end = min(samples.count, trim.map { Int($0.upperBound * sampleRate) } ?? samples.count)
                    guard start < end,
                          let rendered = pitchShift(Array(samples[start ..< end]), cents: 0, rate: Float(rate)),
                          let encoded = encode(rendered), let waveform = makeWaveform(rendered) else { return nil }
                    return (encoded, waveform, Double(rendered.count) / sampleRate)
                }
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    private static func pitchShift(_ samples: [Float], cents: Float, rate: Float = 1.0) -> [Float]? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            return nil
        }
        let tail = Int(sampleRate / 2.0)
        let outputCount = max(1, Int((Double(samples.count) / Double(rate)).rounded()))
        let total = samples.count + tail
        guard let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)), let channel = input.floatChannelData?[0] else {
            return nil
        }
        input.frameLength = AVAudioFrameCount(total)
        for i in 0 ..< total {
            channel[i] = i < samples.count ? samples[i] : 0.0
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let pitch = AVAudioUnitTimePitch()
        pitch.pitch = cents
        pitch.rate = rate
        engine.attach(player)
        engine.attach(pitch)
        engine.connect(player, to: pitch, format: format)
        engine.connect(pitch, to: engine.mainMixerNode, format: format)
        let maximumFrames: AVAudioFrameCount = 4096
        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maximumFrames)
            try engine.start()
        } catch {
            return nil
        }
        defer {
            player.stop()
            engine.stop()
        }
        player.scheduleBuffer(input, completionHandler: nil)
        player.play()

        guard let output = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: maximumFrames) else {
            return nil
        }
        var rendered: [Float] = []
        rendered.reserveCapacity(total)
        var stalls = 0
        while rendered.count < outputCount + Int(Double(tail) / Double(rate)) {
            let frames = AVAudioFrameCount(min(Int(maximumFrames), total - rendered.count))
            let status: AVAudioEngineManualRenderingStatus
            do {
                status = try engine.renderOffline(frames, to: output)
            } catch {
                return nil
            }
            switch status {
            case .success:
                guard let data = output.floatChannelData?[0], output.frameLength > 0 else {
                    return nil
                }
                for i in 0 ..< Int(output.frameLength) {
                    rendered.append(data[i])
                }
                stalls = 0
            case .cannotDoInCurrentContext, .insufficientDataFromInputNode:
                stalls += 1
                if stalls > 64 {
                    return nil
                }
            case .error:
                return nil
            @unknown default:
                return nil
            }
        }
        let latency = max(0, Int((pitch.auAudioUnit.latency * sampleRate).rounded()))
        var result = [Float](repeating: 0.0, count: outputCount)
        for i in 0 ..< outputCount {
            let index = i + latency
            if index < rendered.count {
                result[i] = rendered[index]
            }
        }
        return result
    }

    private struct Biquad {
        var b0: Float
        var b1: Float
        var b2: Float
        var a1: Float
        var a2: Float
        var x1: Float = 0.0
        var x2: Float = 0.0
        var y1: Float = 0.0
        var y2: Float = 0.0

        init(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
            self.b0 = Float(b0 / a0)
            self.b1 = Float(b1 / a0)
            self.b2 = Float(b2 / a0)
            self.a1 = Float(a1 / a0)
            self.a2 = Float(a2 / a0)
        }

        static func lowShelf(frequency: Double, gain: Double, sampleRate: Double) -> Biquad {
            let a = pow(10.0, gain / 40.0)
            let w0 = 2.0 * Double.pi * frequency / sampleRate
            let cosW = cos(w0)
            let alpha = sin(w0) / 2.0 * sqrt(2.0)
            let s = 2.0 * sqrt(a) * alpha
            return Biquad(
                b0: a * ((a + 1.0) - (a - 1.0) * cosW + s),
                b1: 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW),
                b2: a * ((a + 1.0) - (a - 1.0) * cosW - s),
                a0: (a + 1.0) + (a - 1.0) * cosW + s,
                a1: -2.0 * ((a - 1.0) + (a + 1.0) * cosW),
                a2: (a + 1.0) + (a - 1.0) * cosW - s
            )
        }

        static func highShelf(frequency: Double, gain: Double, sampleRate: Double) -> Biquad {
            let a = pow(10.0, gain / 40.0)
            let w0 = 2.0 * Double.pi * frequency / sampleRate
            let cosW = cos(w0)
            let alpha = sin(w0) / 2.0 * sqrt(2.0)
            let s = 2.0 * sqrt(a) * alpha
            return Biquad(
                b0: a * ((a + 1.0) + (a - 1.0) * cosW + s),
                b1: -2.0 * a * ((a - 1.0) + (a + 1.0) * cosW),
                b2: a * ((a + 1.0) + (a - 1.0) * cosW - s),
                a0: (a + 1.0) - (a - 1.0) * cosW + s,
                a1: 2.0 * ((a - 1.0) - (a + 1.0) * cosW),
                a2: (a + 1.0) - (a - 1.0) * cosW - s
            )
        }

        static func peaking(frequency: Double, q: Double, gain: Double, sampleRate: Double) -> Biquad {
            let a = pow(10.0, gain / 40.0)
            let w0 = 2.0 * Double.pi * frequency / sampleRate
            let cosW = cos(w0)
            let alpha = sin(w0) / (2.0 * q)
            return Biquad(
                b0: 1.0 + alpha * a,
                b1: -2.0 * cosW,
                b2: 1.0 - alpha * a,
                a0: 1.0 + alpha / a,
                a1: -2.0 * cosW,
                a2: 1.0 - alpha / a
            )
        }

        mutating func process(_ samples: inout [Float]) {
            for i in 0 ..< samples.count {
                let x = samples[i]
                let y = self.b0 * x + self.b1 * self.x1 + self.b2 * self.x2 - self.a1 * self.y1 - self.a2 * self.y2
                self.x2 = self.x1
                self.x1 = x
                self.y2 = self.y1
                self.y1 = y
                samples[i] = y
            }
        }
    }

    private static func applyEqualizer(_ samples: inout [Float], bands: [Int32]) {
        let frequencies = AyuGramVoiceEffectsSettings.bandFrequencies
        let last = frequencies.count - 1
        for index in 0 ... last {
            let gain = index < bands.count ? Double(AyuGramVoiceEffectsSettings.clampGain(bands[index])) : 0.0
            if gain == 0.0 {
                continue
            }
            var filter: Biquad
            if index == 0 {
                filter = Biquad.lowShelf(frequency: frequencies[index], gain: gain, sampleRate: sampleRate)
            } else if index == last {
                filter = Biquad.highShelf(frequency: frequencies[index], gain: gain, sampleRate: sampleRate)
            } else {
                filter = Biquad.peaking(frequency: frequencies[index], q: 1.1, gain: gain, sampleRate: sampleRate)
            }
            filter.process(&samples)
        }
    }

    private static func applyRobot(_ samples: inout [Float]) {
        let carrier = 2.0 * Float.pi * 32.0 / Float(sampleRate)
        for i in 0 ..< samples.count {
            samples[i] *= sin(carrier * Float(i)) * 1.6
        }
        let delay = Int(sampleRate * 0.0055)
        if samples.count > delay {
            for i in delay ..< samples.count {
                samples[i] += samples[i - delay] * 0.55
            }
        }
        var shaper = Biquad.highShelf(frequency: 2500.0, gain: 4.0, sampleRate: sampleRate)
        shaper.process(&samples)
    }

    private static func speechLevel(_ samples: [Float]) -> Float {
        let window = Int(sampleRate * 0.02)
        if window <= 0 || samples.count < window {
            return 0.0
        }
        var levels: [Float] = []
        var offset = 0
        while offset + window <= samples.count {
            var sum: Float = 0.0
            for i in offset ..< offset + window {
                sum += samples[i] * samples[i]
            }
            levels.append(sqrt(sum / Float(window)))
            offset += window
        }
        let loud = levels.filter { $0 > 0.01 }.sorted()
        if loud.isEmpty {
            return 0.0
        }
        return loud[loud.count / 2]
    }

    private static func applyBleep(_ samples: inout [Float], ranges: [Range<Double>]) {
        let fade = Int(sampleRate * 0.035)
        let level = speechLevel(samples)
        let amplitude = max(0.035, min(0.12, level * 0.75 * Float(2.0).squareRoot()))
        let base = 2.0 * Float.pi * 620.0 / Float(sampleRate)
        let overtone = 2.0 * Float.pi * 1240.0 / Float(sampleRate)
        var smoothed: Float = 0.0
        let smoothing: Float = 0.35
        for range in ranges {
            let start = max(0, Int(range.lowerBound * sampleRate))
            let end = min(samples.count, Int(range.upperBound * sampleRate))
            if end <= start {
                continue
            }
            let length = end - start
            let ramp = min(fade, length / 2)
            for i in start ..< end {
                let position = i - start
                var mix: Float = 1.0
                if ramp > 0 {
                    if position < ramp {
                        mix = 0.5 - 0.5 * cos(Float.pi * Float(position) / Float(ramp))
                    } else if length - position <= ramp {
                        mix = 0.5 - 0.5 * cos(Float.pi * Float(length - position) / Float(ramp))
                    }
                }
                let phase = Float(i - start)
                let raw = (sin(base * phase) + sin(overtone * phase) * 0.12) * amplitude
                smoothed += (raw - smoothed) * smoothing
                samples[i] = samples[i] * (1.0 - mix) + smoothed * mix
            }
        }
    }

    private static func limit(_ samples: inout [Float]) {
        var peak: Float = 0.0
        for value in samples {
            peak = max(peak, abs(value))
        }
        if peak > 0.97 {
            let scale = 0.97 / peak
            for i in 0 ..< samples.count {
                samples[i] *= scale
            }
        }
    }

    fileprivate static func writeTemporaryWave(_ samples: [Float]) -> URL? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)), let channel = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for i in 0 ..< samples.count {
            channel[i] = samples[i]
        }
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "ayuvfx-\(UInt64.random(in: 0 ... UInt64.max)).caf")
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return url
    }
}

private enum AyuGramProfanity {
    private static let russianRoots: [String] = ["хуй", "хуе", "хуя", "хую", "хуи", "еб", "їб", "єб"]
    private static let russianPrefixes: [String] = ["", "а", "о", "у", "на", "по", "за", "до", "вы", "из", "ни", "не", "от", "об", "раз", "рас", "роз", "при", "под", "про", "пере", "недо", "долбо", "съ", "въ", "объ", "отъ", "изъ", "подъ", "разъ", "взъ", "від", "віді"]
    private static let containedRoots: [String] = ["пизд", "пизж", "залуп", "fuck", "shit", "cunt", "nigg"]
    private static let startingRoots: [String] = ["бля", "мудак", "мудил", "мудач", "пидор", "пидар", "пидр", "гандон", "гондон", "шлюх", "курв", "дроч", "сучк", "сучар", "bitch", "asshole", "dickhead", "bastard", "whore", "slut", "faggot", "motherfuck"]
    private static let exactWords: Set<String> = ["сука", "суки", "суке", "суку", "сукой", "сучий", "dick", "dicks", "fag", "fags", "piss"]

    static func normalize(_ word: String) -> String {
        let lowered = word.lowercased().replacingOccurrences(of: "ё", with: "е")
        var scalars = String.UnicodeScalarView()
        for scalar in lowered.unicodeScalars where CharacterSet.letters.contains(scalar) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    static func isProfane(_ raw: String, custom: [String]) -> Bool {
        if raw.contains("*") {
            return true
        }
        let word = normalize(raw)
        if word.isEmpty {
            return false
        }
        for item in custom {
            let normalized = normalize(item)
            if !normalized.isEmpty && word.hasPrefix(normalized) {
                return true
            }
        }
        if exactWords.contains(word) {
            return true
        }
        for root in containedRoots where word.contains(root) {
            return true
        }
        for root in startingRoots where word.hasPrefix(root) {
            return true
        }
        for prefix in russianPrefixes where word.hasPrefix(prefix) {
            let rest = word.dropFirst(prefix.count)
            for root in russianRoots where rest.hasPrefix(root) {
                return true
            }
        }
        return false
    }

    static func detect(samples: [Float], sampleRate: Double, settings: AyuGramVoiceEffectsSettings) -> Signal<AyuGramBleepResult, NoError> {
        return Signal { subscriber in
            let disposable = MetaDisposable()
            let complete: (AyuGramBleepResult) -> Void = { result in
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
            let start: () -> Void = {
                Queue.mainQueue().async {
                    let identifier = settings.language.localeIdentifier
                    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier)), recognizer.supportsOnDeviceRecognition else {
                        complete(AyuGramBleepResult(ranges: [], notice: .bleepUnavailable(identifier)))
                        return
                    }
                    guard let url = AyuGramVoiceEffects.writeTemporaryWave(samples) else {
                        complete(AyuGramBleepResult(ranges: [], notice: .bleepFailed))
                        return
                    }
                    let request = SFSpeechURLRecognitionRequest(url: url)
                    request.requiresOnDeviceRecognition = true
                    request.shouldReportPartialResults = false
                    request.taskHint = .dictation
                    let custom = settings.customWords
                    var finished = false
                    let task = recognizer.recognitionTask(with: request, resultHandler: { result, error in
                        withExtendedLifetime(recognizer, {})
                        if finished {
                            return
                        }
                        if let result, result.isFinal {
                            finished = true
                            try? FileManager.default.removeItem(at: url)
                            var ranges: [Range<Double>] = []
                            for segment in result.bestTranscription.segments where isProfane(segment.substring, custom: custom) {
                                let lower = max(0.0, segment.timestamp - 0.08)
                                let upper = segment.timestamp + max(segment.duration, 0.2) + 0.08
                                ranges.append(lower ..< upper)
                            }
                            complete(AyuGramBleepResult(ranges: ranges, notice: ranges.isEmpty ? nil : .bleeped(ranges.count)))
                        } else if error != nil {
                            finished = true
                            try? FileManager.default.removeItem(at: url)
                            complete(AyuGramBleepResult(ranges: [], notice: .bleepFailed))
                        }
                    })
                    disposable.set(ActionDisposable {
                        Queue.mainQueue().async {
                            if !finished {
                                finished = true
                                task.cancel()
                                try? FileManager.default.removeItem(at: url)
                            }
                        }
                    })
                }
            }
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized:
                start()
            case .notDetermined:
                SFSpeechRecognizer.requestAuthorization { status in
                    if status == .authorized {
                        start()
                    } else {
                        complete(AyuGramBleepResult(ranges: [], notice: .bleepNotAllowed))
                    }
                }
            default:
                complete(AyuGramBleepResult(ranges: [], notice: .bleepNotAllowed))
            }
            return disposable
        }
    }
}
