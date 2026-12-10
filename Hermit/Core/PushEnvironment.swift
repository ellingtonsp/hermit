import Foundation

/// Which Apple push service this copy of the app must use. It's decided by how the app was signed,
/// not by Debug or Release: a Release build installed from Xcode is still signed for development.
enum PushEnvironment {
    static let isSandbox: Bool = {
        let bundle = Bundle.main.bundleURL
        let profiles = [bundle.appending(path: "embedded.mobileprovision"),
                        bundle.appending(path: "Contents/embedded.provisionprofile")]
        // TestFlight and App Store copies carry no profile, and always use production.
        guard let data = profiles.lazy.compactMap({ try? Data(contentsOf: $0) }).first else { return false }
        return isDevelopment(profile: String(decoding: data, as: UTF8.self))
    }()

    nonisolated static func isDevelopment(profile: String) -> Bool {
        profile.contains(/<key>aps-environment<\/key>\s*<string>development<\/string>/)
    }
}
