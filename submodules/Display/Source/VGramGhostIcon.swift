import Foundation

/// Resources are installed by the IPA post-processor and verified before release.
public struct VGramGhostIcon: Decodable {
    public let id: String
    public let name: String
    public let ru: String
    public let light: Bool

    public var isPrimary: Bool { return id == "VGQuartz" }
    public var originalURL: URL? {
        return Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "VGRAMIcons")
    }
    public static let all: [VGramGhostIcon] = {
        guard let url = Bundle.main.url(forResource: "Catalog", withExtension: "plist", subdirectory: "VGRAMIcons"),
              let data = try? Data(contentsOf: url),
              let entries = try? PropertyListDecoder().decode([VGramGhostIcon].self, from: data) else { return [] }
        return entries
    }()
    public static func selected(_ systemName: String?) -> VGramGhostIcon? {
        let id = (systemName == nil || systemName == "SGDefault") ? "VGQuartz" : systemName
        return all.first { $0.id == id }
    }
}
