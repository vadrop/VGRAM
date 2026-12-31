import Foundation
import Postbox

// MARK: Swiftgram Mod — marks a message that was deleted server-side (delete-for-everyone,
// channel clean-up) but kept locally by the anti-revoke mod. Drives the optional
// "deleted" marker in the message timestamp label.
public class SGDeletedMessageAttribute: MessageAttribute {
    public let timestamp: Int32
    
    public init(timestamp: Int32) {
        self.timestamp = timestamp
    }
    
    required public init(decoder: PostboxDecoder) {
        self.timestamp = decoder.decodeInt32ForKey("t", orElse: 0)
    }
    
    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.timestamp, forKey: "t")
    }
}

/// Presentation-only metadata carried by an archived journal bubble, never written to Postbox.
public final class VGJournalEventAttribute: MessageAttribute {
    public enum Kind: Int32 { case deletionDetected = 0, expirationDetected = 1, edited = 2 }
    public let kind: Kind
    public let timestamp: Int32
    public let originalTimestamp: Int32?
    public init(kind: Kind, timestamp: Int32, originalTimestamp: Int32?) {
        self.kind = kind
        self.timestamp = timestamp
        self.originalTimestamp = originalTimestamp
    }
    public required init(decoder: PostboxDecoder) {
        self.kind = Kind(rawValue: decoder.decodeInt32ForKey("k", orElse: 0)) ?? .deletionDetected
        self.timestamp = decoder.decodeInt32ForKey("t", orElse: 0)
        let original = decoder.decodeInt32ForKey("o", orElse: 0)
        self.originalTimestamp = original > 0 ? original : nil
    }
    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.kind.rawValue, forKey: "k")
        encoder.encodeInt32(self.timestamp, forKey: "t")
        encoder.encodeInt32(self.originalTimestamp ?? 0, forKey: "o")
    }
}

/// Archive times describe recorded events. A missing legacy timestamp is unknown, never 1970.
public func vgJournalTimestampText(_ timestamp: Int32, ru: Bool, timeZone: TimeZone = .current, compact: Bool = false) -> String {
    guard timestamp > 0 else { return ru ? "Время неизвестно" : "Time unknown" }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let c = calendar.dateComponents([.year,.month,.day,.hour,.minute,.second], from: Date(timeIntervalSince1970: Double(timestamp)))
    let year = c.year ?? 0, month = c.month ?? 0, day = c.day ?? 0
    let time = String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    if compact { return String(format: "%02d.%02d", day, month) + " " + time }
    let date = ru ? String(format: "%02d.%02d.%04d", day, month, year) : String(format: "%04d-%02d-%02d", year, month, day)
    return date + " " + time
}
