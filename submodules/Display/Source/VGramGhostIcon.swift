import Foundation

/// Resources are installed by the IPA post-processor and verified before release.
public struct VGramGhostIcon: Decodable {
    public let id: String
    public let name: String
    public let ru: String
    public let light: Bool

    public var isPrimary: Bool { return id == VGramAppIconPolicy.primaryID }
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
            return ["SGDefault": "VGQuartz", "VGPrimaryGhost": "VGQuartz",
                    "VGShade4": "VGQuartz", "VGShade9": "VGShade1",
                    "VGShade5": "VGShade8", "VGShade10": "VGShade2", "VGShade11": "VGShade3",
                    "VGShade12": "VGShade6", "VGShade13": "VGShade7"]
        }
        return map
    }()
    public static func canonicalID(_ systemName: String?) -> String {
        let id = systemName ?? VGramAppIconPolicy.primaryID
        return aliases[id] ?? id
    }
    public static func selected(_ systemName: String?) -> VGramGhostIcon? {
        let id = canonicalID(systemName)
        return all.first { $0.id == id }
    }
}

/// Icon switching never uses nil for the VGRAM default: nil can be reported
/// as successful even when a re-signed upgrade retains a cached system icon.
public enum VGramAppIconPolicy {
    public static let primaryID = "VGQuartz"
    public static let namedPrimaryID = "VGPrimaryGhost"
    public static let migrationKey = "vg.appIcon.namedPrimaryRepair.4107"
    public static let didChange = Notification.Name("VGramAppIconDidChange")

    public static func targets(canonicalRequested: String, current: String?, available: Set<String>) -> [String] {
        if canonicalRequested != primaryID {
            return available.contains(canonicalRequested) ? [canonicalRequested] : []
        }
        // A different technical ID with exactly the same artwork makes an
        // explicit Restore tap a real switch even when the first ID is active.
        let preferred = current == namedPrimaryID ? [primaryID, namedPrimaryID] : [namedPrimaryID, primaryID]
        return preferred.filter { available.contains($0) && $0 != current }
    }

    public static func needsInitialRepair(current: String?, canonicalCurrent: String, visibleIDs: Set<String>) -> Bool {
        // Existing selected characters (including their old alias names)
        // stay selected. Only default/obsolete/non-VGRAM system IDs change.
        if current == namedPrimaryID || current == primaryID { return false }
        if current != nil && canonicalCurrent != primaryID && visibleIDs.contains(canonicalCurrent) { return false }
        return true
    }
}
