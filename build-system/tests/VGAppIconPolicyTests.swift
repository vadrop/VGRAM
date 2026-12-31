import Foundation

@main
struct VGAppIconPolicyTests {
    static func main() {
        let base = VGramAppIconPolicy.primaryID
        let named = VGramAppIconPolicy.namedPrimaryID
        let visible: Set<String> = [base, "VGShade1", "VGShade8", "VGShade2", "VGShade3", "VGShade6", "VGShade7", "VGOrbWhite", "VGOrbBlack"]
        let available = visible.union([named, "SGDefault", "VGShade5"])

        // Restore is a real named switch even if the OS currently reports nil.
        precondition(VGramAppIconPolicy.targets(canonicalRequested: base, current: nil, available: available) == [named, base])
        precondition(VGramAppIconPolicy.targets(canonicalRequested: base, current: "VGShade8", available: available) == [named, base])
        precondition(VGramAppIconPolicy.targets(canonicalRequested: base, current: base, available: available) == [named])
        precondition(VGramAppIconPolicy.targets(canonicalRequested: base, current: named, available: available) == [base])
        precondition(VGramAppIconPolicy.targets(canonicalRequested: base, current: nil, available: [base]) == [base])
        precondition(VGramAppIconPolicy.targets(canonicalRequested: base, current: nil, available: []) == [])
        precondition(VGramAppIconPolicy.targets(canonicalRequested: "VGShade7", current: named, available: available) == ["VGShade7"])

        // Existing selected characters survive update; cached airplane/default
        // states and obsolete upstream IDs get exactly one repair target.
        precondition(VGramAppIconPolicy.needsInitialRepair(current: nil, canonicalCurrent: base, visibleIDs: visible))
        precondition(VGramAppIconPolicy.needsInitialRepair(current: "SGDefault", canonicalCurrent: base, visibleIDs: visible))
        precondition(VGramAppIconPolicy.needsInitialRepair(current: "BlueClassic", canonicalCurrent: base, visibleIDs: visible))
        precondition(VGramAppIconPolicy.needsInitialRepair(current: "UnknownLegacyIcon", canonicalCurrent: "UnknownLegacyIcon", visibleIDs: visible))
        precondition(!VGramAppIconPolicy.needsInitialRepair(current: named, canonicalCurrent: base, visibleIDs: visible))
        precondition(!VGramAppIconPolicy.needsInitialRepair(current: base, canonicalCurrent: base, visibleIDs: visible))
        for id in visible {
            precondition(VGramGhostIcon.canonicalID(id) == id)
            precondition(!VGramAppIconPolicy.needsInitialRepair(current: id, canonicalCurrent: id, visibleIDs: visible))
        }
        precondition(VGramGhostIcon.canonicalID(nil) == base)
        precondition(VGramGhostIcon.canonicalID(named) == base)
        precondition(VGramGhostIcon.canonicalID("SGDefault") == base)
        precondition(VGramGhostIcon.canonicalID("VGShade5") == "VGShade8")
        precondition(!VGramAppIconPolicy.needsInitialRepair(current: "VGShade5", canonicalCurrent: "VGShade8", visibleIDs: visible))
        print("VGRAM: named restore, legacy/default migration, chosen ghosts preserved")
    }
}
