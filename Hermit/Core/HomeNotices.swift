import Foundation

/// What the inbox raises by itself: a newer plugin on the Mac, and a single offer to set Tidings up.
enum HomeNotices {
    static let tidingsOfferKey = "tidingsOfferSeen"
    /// The Mac asks GitHub each time it's asked, so the inbox asks it no more often than this.
    static let updateCheckEvery: TimeInterval = 3600

    /// The oldest plugin that has everything this app uses. Raise it when the app gains something that needs a
    /// newer one; `scripts/preflight.sh` checks it's no newer than the plugin beside it.
    nonisolated static let neededPlugin = "0.75.61"

    /// Whether this app has something the plugin on the computer is too old for.
    nonisolated static func needsPluginUpdate(_ update: HermesAPI.BridgeUpdate?) -> Bool {
        guard let installed = update?.installed else { return false }
        return installed.compare(neededPlugin, options: .numeric) == .orderedAscending
    }

    /// An older plugin is why a feature is missing or broken, so this shows until it's updated. Closing it
    /// lasts until the app next starts. A computer that updates itself is left to it, unless that didn't work.
    nonisolated static func showsPluginUpdate(_ update: HermesAPI.BridgeUpdate?, closed: Bool, demo: Bool) -> Bool {
        guard let update, !demo, !closed else { return false }
        if update.request?.going == true { return true }
        return update.available && (update.auto != true || update.failed == true)
    }

    /// Offered once, to someone whose Mac has Tidings and who hasn't switched it on. It waits its turn
    /// behind anything that needs doing first.
    nonisolated static func showsTidingsOffer(tidingsOn: Bool?, seen: Bool, demo: Bool, busy: Bool) -> Bool {
        tidingsOn == false && !seen && !demo && !busy
    }
}
