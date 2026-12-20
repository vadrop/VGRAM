import Foundation
import Postbox

// Keep Postbox serialization inside TelegramCore. UI modules only store opaque data.
public enum VGLocalGiftCodec {
    public static func decode(_ data: Data) -> StarGift.UniqueGift? {
        return PostboxDecoder(buffer: MemoryBuffer(data: data)).decodeObjectForKey("_", decoder: { StarGift.UniqueGift(decoder: $0) }) as? StarGift.UniqueGift
    }

    public static func encode(_ gift: StarGift.UniqueGift) -> Data {
        let encoder = PostboxEncoder()
        encoder.encodeObject(gift, forKey: "_")
        return encoder.makeData()
    }
}
