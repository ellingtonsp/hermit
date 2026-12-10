import Foundation

/// Which copy of the app this is. A Dev build has its own ID, so it sits beside the App Store one with
/// its own keys, shared folder and notifications. Extensions read the same value from their own Info.plist.
enum AppIdentity {
    static let production = "com.ellington.hermit"
    static let team = "625KS7SUF9"

    /// The main app's bundle ID, also when read from inside an extension.
    static let id = Bundle.main.object(forInfoDictionaryKey: "HermitID") as? String ?? production
    static let group = "group.\(id)"
    static let keychainGroup = "\(team).\(id).shared"
    static let isDev = id != production
}
