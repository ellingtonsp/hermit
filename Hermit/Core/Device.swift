import UIKit

/// What to call the thing in the owner's hand, so text never says iPhone on an iPad or a Mac.
enum Device {
    static var isMac: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }

    /// What the computer Hermes runs on lists this device as, among those that hold a key of their own.
    @MainActor static var label: String {
        // iOS only tells an app "iPhone", not what the owner called it, so the copy of the app is named too:
        // "iPhone · Hermit Dev" is at least told apart from "iPhone · Hermit" in a list.
        let given = UIDevice.current.name
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Hermit"
        return given.isEmpty || given == name ? "\(name) · \(app)" : given
    }

    @MainActor static var name: String {
        #if targetEnvironment(macCatalyst)
        "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }
}

/// The computer Hermes runs on. Mostly a Mac, but it can be a Linux machine or a server, and then the app
/// shouldn't say "your Mac" or offer what only a Mac can do.
enum Host {
    private static let key = "hostPlatform"

    /// "mac" or "linux", as the bridge last reported it. A bridge too old to say is on a Mac.
    static var platform: String { UserDefaults.standard.string(forKey: key) ?? "mac" }
    static var isMac: Bool { platform != "linux" }
    /// What to call it in a sentence: "your Mac", "your server".
    static var name: String { isMac ? "Mac" : "server" }

    static func noted(_ reported: String?) {
        let platform = reported == "linux" ? "linux" : "mac"
        if platform != Host.platform { UserDefaults.standard.set(platform, forKey: key) }
    }

    /// Before pairing, and after disconnecting, nothing is known about it.
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
}
