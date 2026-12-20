import Foundation
import TelegramCore
import SwiftSignalKit

public func ayuGramRawPeerId(_ peerId: EnginePeer.Id) -> Int64 {
    return peerId.id._internalGetInt64Value()
}

public func ayuGramFakeDisplayGift(_ gift: StarGift.UniqueGift) -> StarGift.UniqueGift {
    return gift.withResellAmounts(nil)
}

public final class AyuGramFakeNftResolver {
    public static let shared = AyuGramFakeNftResolver()
    public func fetch(engine: TelegramEngine, slug: String) -> Signal<StarGift.UniqueGift, GetUniqueStarGiftError> {
        engine.payments.getUniqueStarGift(slug: slug)
    }
}

public enum AyuGramProfileNft {
    public static func parseSlug(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: "nft/", options: .caseInsensitive) {
            text = String(text[range.upperBound...])
        } else if let range = text.range(of: "slug=", options: .caseInsensitive) {
            text = String(text[range.upperBound...])
        }
        if let index = text.firstIndex(where: { $0 == "?" || $0 == "#" || $0 == "/" || $0 == "&" || $0 == " " }) {
            text = String(text[..<index])
        }
        return AyuGramProfileNft.isValidSlug(text) ? text : nil
    }

    public static func isValidSlug(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return false
        }
        let name = Array(parts[0].unicodeScalars)
        let number = Array(parts[1].unicodeScalars)
        guard name.count >= 2, name.count <= 48, number.count >= 1, number.count <= 7 else {
            return false
        }
        func isLetter(_ scalar: Unicode.Scalar) -> Bool {
            return (scalar >= "a" && scalar <= "z") || (scalar >= "A" && scalar <= "Z")
        }
        func isDigit(_ scalar: Unicode.Scalar) -> Bool {
            return scalar >= "0" && scalar <= "9"
        }
        guard isLetter(name[0]), name.allSatisfy({ isLetter($0) || isDigit($0) }) else {
            return false
        }
        guard number[0] != "0", number.allSatisfy({ isDigit($0) }) else {
            return false
        }
        return true
    }

}
