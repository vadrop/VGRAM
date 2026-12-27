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
    // Old alternate IDs remain valid in the installed plist, but never become
    // extra choices in a newer collection. Normalize selection and PNG export.
    private static let aliases: [String: String] = {
        guard let url = Bundle.main.url(forResource: "Aliases", withExtension: "plist", subdirectory: "VGRAMIcons"),
              let data = try? Data(contentsOf: url),
              let map = try? PropertyListDecoder().decode([String: String].self, from: data) else {
            return ["SGDefault": "VGQuartz", "VGShade4": "VGQuartz", "VGShade9": "VGShade1",
                    "VGShade5": "VGShade8", "VGShade10": "VGShade2", "VGShade11": "VGShade3",
                    "VGShade12": "VGShade6", "VGShade13": "VGShade7"]
        }
        return map
    }()
    public static func canonicalID(_ systemName: String?) -> String {
        let id = systemName ?? "VGQuartz"
        return aliases[id] ?? id
    }
    public static func selected(_ systemName: String?) -> VGramGhostIcon? {
        let id = canonicalID(systemName)
        return all.first { $0.id == id }
    }
}
