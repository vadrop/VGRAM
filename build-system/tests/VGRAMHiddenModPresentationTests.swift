import Foundation

@main
struct VGRAMHiddenModPresentationTests {
    static func main() {
        let suite = "VGRAMHiddenModPresentationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let surfaces = VGRAMHiddenModPresentation.allCases
        precondition(Set(surfaces.map(\.rawValue)).count == 7)
        // Missing preferences on existing installations preserve the original mask behaviour.
        for surface in surfaces {
            precondition(!surface.isKept(defaults: defaults))
            precondition(surface.allowsPresentation(whenHidden: false, defaults: defaults))
            precondition(!surface.allowsPresentation(whenHidden: true, defaults: defaults))
        }
        // All independent exception combinations, both mask states, and both baseline feature states.
        for bits in 0..<(1 << surfaces.count) {
            for (index, surface) in surfaces.enumerated() {
                defaults.set(bits & (1 << index) != 0, forKey: surface.rawValue)
            }
            let reloaded = UserDefaults(suiteName: suite)!
            for (index, surface) in surfaces.enumerated() {
                let kept = bits & (1 << index) != 0
                precondition(surface.isKept(defaults: reloaded) == kept)
                for mask in [false, true] {
                    for baseline in [false, true] {
                        precondition(surface.isVisible(ifPreviouslyVisible: baseline, whenHidden: mask, defaults: reloaded) == (baseline && (!mask || kept)))
                        precondition(surface.allowsPresentation(whenHidden: mask, defaults: reloaded) == (!mask || kept))
                    }
                }
            }
        }
        print("VGRAM visibility exception matrix passed")
    }
}
