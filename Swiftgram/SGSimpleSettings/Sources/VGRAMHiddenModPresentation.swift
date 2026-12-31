import Foundation

/// Preferences for presenting an already enabled feature when the optional UI mask is on.
/// This never changes whether a feature is enabled or how its data is collected/stored.
public enum VGRAMHiddenModPresentation: String, CaseIterable {
    case musicTab = "vadogram.keepMusicTabWhenHidden"
    case deletedMessages = "vadogram.keepDeletedMessagesWhenHidden"
    case editIndicators = "vadogram.keepEditIndicatorsWhenHidden"

    case notesTab = "vadogram.keepNotesTabWhenHidden"
    case remindersTab = "vadogram.keepRemindersTabWhenHidden"
    case spotifyTab = "vadogram.keepSpotifyTabWhenHidden"
    case newsTab = "vadogram.keepNewsTabWhenHidden"
    public func isKept(defaults: UserDefaults = .standard) -> Bool {
        return defaults.object(forKey: self.rawValue) as? Bool ?? false
    }

    public func allowsPresentation(whenHidden: Bool, defaults: UserDefaults = .standard) -> Bool {
        return !whenHidden || self.isKept(defaults: defaults)
    }

    public func isVisible(ifPreviouslyVisible: Bool, whenHidden: Bool, defaults: UserDefaults = .standard) -> Bool {
        return ifPreviouslyVisible && self.allowsPresentation(whenHidden: whenHidden, defaults: defaults)
    }
}
