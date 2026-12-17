import Foundation

public let FALLBACK_BASE_BUNDLE_ID: String = "app.swiftgram.ios"

public func sgBaseBundleIdentifier() -> String {
    let baseBundleId: String
    if let bundleId: String = Bundle.main.bundleIdentifier {
        if Bundle.main.bundlePath.hasSuffix(".appex") {
            if let lastDotRange: Range<String.Index> = bundleId.range(of: ".", options: [.backwards]) {
                baseBundleId = String(bundleId[..<lastDotRange.lowerBound])
            } else {
                baseBundleId = FALLBACK_BASE_BUNDLE_ID
            }
        } else {
            baseBundleId = bundleId
        }
    } else {
        baseBundleId = FALLBACK_BASE_BUNDLE_ID
    }
    return baseBundleId
}

public func sgAppGroupIdentifier() -> String {
    let result: String = vgResolvedAppGroupIdentifier(baseAppBundleId: sgBaseBundleIdentifier())
    
    #if DEBUG
    print("APP_GROUP_IDENTIFIER: \(result)")
    #endif
    
    return result
}


// MARK: VGram — sideloading tools (LCSign, Sideloadly) may give the app group another name when they re-sign.
// The app and its extensions then can't find "group.<bundle id>" and the share sheet opens empty.
// Use the expected group when it works; otherwise take the group the signing profile actually grants.
private var vgCachedAppGroups: [String: String] = [:]
private let vgCachedAppGroupsLock = NSLock()

public func vgResolvedAppGroupIdentifier(baseAppBundleId: String) -> String {
    let expected = "group.\(baseAppBundleId)"
    vgCachedAppGroupsLock.lock()
    defer { vgCachedAppGroupsLock.unlock() }
    if let cached = vgCachedAppGroups[baseAppBundleId] {
        return cached
    }
    var result = expected
    // Retain a previously used, still entitled group across profile renewals.
    let previous = UserDefaults.standard.string(forKey:"vg.accountStore.v1")
    if let previous, previous.hasPrefix("group."), vgProvisionedAppGroups().contains(previous),
       FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:previous) != nil {
        result = previous
    } else if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: expected) == nil {
        for group in vgProvisionedAppGroups() where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
            result = group
            break
        }
    }
    vgCachedAppGroups[baseAppBundleId] = result
    return result
}

/// The app groups listed in the embedded provisioning profile of this app or extension.
public func vgProvisionedAppGroups() -> [String] {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url) else {
        return []
    }
    guard let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), options: [], in: start.lowerBound ..< data.endIndex) else {
        return []
    }
    let plistData = data.subdata(in: start.lowerBound ..< end.upperBound)
    guard let plist = (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any], let entitlements = plist["Entitlements"] as? [String: Any] else {
        return []
    }
    return (entitlements["com.apple.security.application-groups"] as? [String]) ?? []
}
