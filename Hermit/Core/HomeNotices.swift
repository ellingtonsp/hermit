import Foundation

/// What the inbox raises by itself: a newer plugin on the Mac, and a single offer to set Tidings up.
enum HomeNotices {
    static let tidingsOfferKey = "tidingsOfferSeen"
    /// The Mac asks GitHub each time it's asked, so the inbox asks it no more often than this.
    static let updateCheckEvery: TimeInterval = 3600

    /// An older plugin is why a feature is missing or broken, so this shows until it's updated. Closing it
    /// lasts until the app next starts.
    nonisolated static func showsPluginUpdate(_ update: HermesAPI.BridgeUpdate?, closed: Bool, demo: Bool) -> Bool {
        guard let update, !demo, !closed else { return false }
        return update.available
    }

    /// Offered once, to someone whose Mac has Tidings and who hasn't switched it on. It waits its turn
    /// behind anything that needs doing first.
    nonisolated static func showsTidingsOffer(tidingsOn: Bool?, seen: Bool, demo: Bool, busy: Bool) -> Bool {
        tidingsOn == false && !seen && !demo && !busy
    }
}
